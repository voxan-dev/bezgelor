defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Blades do
  @moduledoc """
  Blades that fly out from a miniboss of the Sanctuary of the Swordmaiden: Torian's Blade Dance and the waves of
  Dareia's Wicked Slash.

  The client's tables (derived): each blade is an aura of its own (Torian 63600 ... 63647, Dareia 63792, 63793, 63795:
  2 m round the unit it lies on, 2 s) on the positional unit Creature2 54016 its base names, which a "Move Angle" spell
  (63599 ... 63638, ForcedMove kind 3) sends 30 m straight ahead in 2 s, turned by the angle in both names. The server
  runs no such field for a creature, so the miniboss's script does: it spawns the unit at its own feet, lays the aura on
  it for its looks, sends it along the ground and strikes whoever it passes.

  Designed: a player is struck by one blade of a throw at most (as by the shards of Wrathbone's Magma Rock). All of them
  start stacked at the miniboss, and the aura's tick of 250 ms would strike whoever stands there four times over.
  """

  alias BezgelorWorld.Script.{Context, Encounter}
  alias BezgelorWorld.Spell.TravellingField

  @unit 54_016
  @run_m 30.0
  @fly_ms 2_000
  @radius_m 2.0
  # (how far above or below a blade a player can stand and be struck)
  @height_m 4.0
  @look_ms 100

  @doc "The time between two looks at whom the blades pass."
  def look_ms, do: @look_ms

  @doc """
  Throw a blade for each `{aura, degrees}` from the script's owner, turned from its facing. `hit` is the Spell4 that
  strikes a player a blade passes, or `:aura`: the blade's own aura does, laid on that player alone. The actions and
  the throw to keep for `look/2`.
  """
  def throw(ctx, auras, hit) do
    n = System.unique_integer([:positive])
    difficulty = if Encounter.difficulty(ctx) == "veteran", do: 1, else: 0
    players = for p <- Context.players(ctx), do: p.guid

    case Context.owner(ctx) do
      %{position: {_, _, _} = from} = boss ->
        facing = elem(boss[:rotation] || {0.0, 0.0, 0.0}, 0)

        blades =
          for {{aura, degrees}, i} <- Enum.with_index(auras),
              do: %{tag: {:blade, n, i}, aura: aura, yaw: facing + degrees * :math.pi() / 180}

        actions =
          for b <- blades,
              action <- [
                {:spawn, @unit, from,
                 %{
                   tag: b.tag,
                   faction: boss.faction,
                   level: boss.level,
                   yaw: b.yaw,
                   inherit_stats: true
                 }},
                {:set_flags, {:spawned, b.tag},
                 %{passive: true, invulnerable: true, untargetable: true, difficulty: difficulty}},
                {:auto_attack, {:spawned, b.tag}, false},
                # (for its looks: whom it strikes is `look/2`'s)
                {:cast, {:spawned, b.tag}, b.aura, :self,
                 spared: players, skip_proxies: List.wrap(hit), keep_aura_open: true},
                {:move_path, {:spawned, b.tag}, path(from, b.yaw, ctx.world_id),
                 @run_m * 1000 / @fly_ms}
              ],
              do: action

        {actions,
         %{blades: blades, from: from, hit: hit, at: Context.now(ctx), seen_ms: 0, struck: []}}

      _ ->
        {[], nil}
    end
  end

  @doc """
  Where the blades of `throws` are now: whom they strike, those that are done. `{actions, throws still flying}`.
  """
  def look(throws, ctx) do
    now = Context.now(ctx)

    Enum.reduce(throws, {[], []}, fn t, {actions, kept} ->
      ms = now - t.at
      {cx, cy, cz} = t.from

      struck =
        for %{alive?: true, guid: guid, position: {x, y, z}} <- Context.players(ctx),
            guid not in t.struck,
            abs(y - cy) <= @height_m,
            blade =
              Enum.find(t.blades, &passed?(&1.yaw, {x - cx, z - cz}, along(t.seen_ms), along(ms))),
            do: {guid, blade}

      casts = for {guid, blade} <- struck, do: strike(t.hit, blade, guid, ctx)
      t = %{t | seen_ms: ms, struck: Enum.map(struck, &elem(&1, 0)) ++ t.struck}

      # (gone a look later than its flight's end, so its last strike is cast)
      if ms >= @fly_ms + @look_ms,
        do: {actions ++ casts ++ gone([t]), kept},
        else: {actions ++ casts, kept ++ [t]}
    end)
  end

  defp strike(:aura, blade, guid, ctx) do
    others = for p <- Context.players(ctx), p.guid != guid, do: p.guid
    {:cast, {:spawned, blade.tag}, blade.aura, guid, spared: others, draw_telegraphs: false}
  end

  defp strike(hit, blade, guid, _ctx), do: {:cast, {:spawned, blade.tag}, hit, guid}

  @doc "Every blade of `throws` goes."
  def gone(throws), do: for(t <- throws, b <- t.blades, do: {:despawn, {:spawned, b.tag}})

  defp path(from, yaw, world_id),
    do:
      for({_ms, point} <- TravellingField.path({@run_m, @fly_ms}, from, yaw, world_id), do: point)

  defp along(ms), do: @run_m * min(ms, @fly_ms) / @fly_ms

  # Did a blade that went from `a` to `b` metres along `yaw` come within its radius of the point?
  defp passed?(yaw, {dx, dz}, a, b) do
    {fx, fz} = {-:math.sin(yaw), -:math.cos(yaw)}
    nearest = (dx * fx + dz * fz) |> max(a) |> min(b)
    :math.sqrt((dx - fx * nearest) ** 2 + (dz - fz * nearest) ** 2) <= @radius_m
  end
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Torian do
  @moduledoc """
  Corrupted Edgesmith Torian (Creature2 28985 / 28986): his abilities follow one another instead of running on clocks of
  their own, and every Moment of Opportunity is followed at once by Crippling Slash (reference, runs after free-to-play:
  normal https://www.youtube.com/watch?v=4IhmjnZMPHM&t=383s, veteran https://www.youtube.com/watch?v=5E-aCD8zy0k&t=481s).
  Which comes after which, and when, is the encounter's `extra.next` (ability name, then `[next, ms]` from its cast).

  Blade Dance (63649) is a channel of 25 s whose pulse each second picks one of four variants (63602, 63648, 63656, 63657:
  four blades 90 degrees apart, turned by 0, 45, 22.5 or 67.5; derived). The channel stays the spell's, so an
  interrupt ends it; the blades are thrown here (`Blades`).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.{Context, Encounter}
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Blades
  alias BezgelorWorld.Zone.CreatureCombat

  @blade_dance 63_649
  @pulse_ms 1_000
  @pulses 25
  @hit 63_616
  # Crippling Slash: from its cast to the first dash (its cast time), and the dash with whom it takes.
  @slashes %{43_085 => 3_000, 63_679 => 1_000}
  @dash 43_086
  @dash_ms 1_000
  @dashes 5
  @dash_from_m 5.0
  @dash_to_m 30.0
  @slash_pulse 63_672
  # The spells of a pulse, which the server would cast at his feet and leave there.
  @variants [63_602, 63_648, 63_656, 63_657]
  @auras [
    [{63_600, 0}, {63_618, 90}, {63_620, 180}, {63_624, 270}],
    [{63_617, 45}, {63_619, 135}, {63_621, 225}, {63_625, 315}],
    [{63_639, 22.5}, {63_641, 112.5}, {63_644, 202.5}, {63_646, 292.5}],
    [{63_640, 67.5}, {63_642, 157.5}, {63_645, 247.5}, {63_647, 337.5}]
  ]
  # (the Moment of Opportunity has taken hold by then: the ability waits for its end)
  @after_interrupt_ms 300

  @impl true
  def on_load(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {[{:set_flags, :self, %{scripted_proxies: [@slash_pulse | @variants]}}],
       Map.merge(state(ctx), %{dance: nil, slash: nil, throws: []})}
    end)
  end

  @impl true
  def on_timer({:ability, index}, data, ctx) do
    {actions, _state} =
      result = Encounter.chain(super({:ability, index}, data, ctx), ctx, fn _ctx -> :ok end)

    case Enum.find_value(actions, &cast_spell/1) do
      nil ->
        result

      spell ->
        Encounter.chain(result, ctx, &followed(Enum.at(args(ctx).abilities, index), spell, &1))
    end
  end

  # A pulse of Blade Dance: four blades. (`dance`: a channel that ended has another number, or none.)
  def on_timer({:pulse, dance, n}, _data, ctx) do
    s = state(ctx)

    if s.dance == dance do
      {actions, thrown} = Blades.throw(ctx, Enum.random(@auras), @hit)
      more = if n < @pulses, do: [{:timer, {:pulse, dance, n + 1}, @pulse_ms}], else: []
      {actions ++ more ++ looks(s.throws), %{s | throws: s.throws ++ List.wrap(thrown)}}
    else
      :ok
    end
  end

  # A dash of Crippling Slash. (`slash`: as `dance`. A stunned Torian dashes no more.)
  def on_timer({:dash, slash, n}, _data, ctx) do
    if state(ctx).slash == slash and not incapacitated?(ctx) do
      more = if n < @dashes, do: [{:timer, {:dash, slash, n + 1}, @dash_ms}], else: []
      for(p <- far_player(ctx), do: {:cast, :self, @dash, p.guid}) ++ more
    else
      :ok
    end
  end

  def on_timer(:blades, _data, ctx) do
    s = state(ctx)
    {actions, throws} = Blades.look(s.throws, ctx)
    more = if throws == [], do: [], else: [{:timer, :blades, Blades.look_ms()}]
    {actions ++ more, %{s | throws: throws}}
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  # An interrupt that got through: Crippling Slash as soon as his Moment of Opportunity is over.
  @impl true
  def on_interrupted(spell4_ids, ctx) do
    Encounter.chain(super(spell4_ids, ctx), ctx, fn ctx ->
      {rest(ctx) ++ start(ctx, get_in(args(ctx).extra, ["after_interrupt"]), @after_interrupt_ms),
       %{state(ctx) | dance: nil, slash: nil}}
    end)
  end

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, &over/1)

  @impl true
  def on_death(killer, ctx), do: Encounter.chain(super(killer, ctx), ctx, &over/1)

  defp over(ctx),
    do: {Blades.gone(state(ctx).throws), %{state(ctx) | dance: nil, slash: nil, throws: []}}

  # An ability went off: the one after it is set, and Blade Dance begins to pulse.
  defp followed(ability, spell, ctx) do
    s = state(ctx)
    [next, ms] = get_in(args(ctx).extra, ["next", ability.name]) || [nil, 0]
    actions = rest(ctx) ++ start(ctx, next, ms)

    n = System.unique_integer([:positive])

    case spell do
      @blade_dance ->
        {actions ++ [{:timer, {:pulse, n, 1}, @pulse_ms}], %{s | dance: n, slash: nil}}

      spell when is_map_key(@slashes, spell) ->
        {actions ++ [{:timer, {:dash, n, 1}, @slashes[spell]}], %{s | dance: nil, slash: n}}

      _ ->
        {actions, %{s | dance: nil, slash: nil}}
    end
  end

  # One player of those the dash reaches, as a list ([]: none is that far away, and he stays).
  defp far_player(ctx) do
    case Context.owner(ctx) do
      %{position: at} ->
        ctx
        |> Context.players()
        |> Enum.filter(
          &(&1.alive? and distance(at, &1.position) >= @dash_from_m and
              distance(at, &1.position) <= @dash_to_m)
        )
        |> Enum.take_random(1)

      _ ->
        []
    end
  end

  defp distance({ax, _ay, az}, {bx, _by, bz}), do: :math.sqrt((ax - bx) ** 2 + (az - bz) ** 2)

  defp incapacitated?(ctx) do
    case Context.owner(ctx) do
      %{} = c -> CreatureCombat.incapacitated?(c, Context.now(ctx))
      _ -> true
    end
  end

  # (one ability at a time is under way)
  defp rest(ctx), do: for(a <- args(ctx).abilities, do: {:cancel_timer, {:ability, a.index}})

  defp start(ctx, name, ms) do
    case Enum.find(args(ctx).abilities, &(&1.name == name)) do
      nil -> []
      a -> [{:timer, {:ability, a.index}, ms}]
    end
  end

  # (the looks go on while a blade flies: started with the first)
  defp looks([]), do: [{:timer, :blades, Blades.look_ms()}]
  defp looks(_flying), do: []

  defp cast_spell({:cast, :self, spell, _}), do: spell
  defp cast_spell({:cast, :self, spell, _, _}), do: spell
  defp cast_spell(_), do: nil
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Dareia do
  @moduledoc """
  Corrupted Deathbringer Dareia (Creature2 28995 / 28996): the encounter block plus the waves of her Wicked Slash
  (43226, derived): its first swing (its phase at 300 ms) sends one 45 degrees to either side (63793, 63795), its second
  (at 800 ms) one straight ahead (63792). They fly as Torian's blades do (`Blades`).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.Encounter
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Blades

  @wicked_slash 43_226
  # (from the cast: ms, the waves)
  @waves [{300, [{63_793, 45}, {63_795, 315}]}, {800, [{63_792, 0}]}]

  @impl true
  def on_load(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {[{:set_flags, :self, %{scripted_proxies: [63_792, 63_793, 63_795]}}],
       Map.put(state(ctx), :throws, [])}
    end)
  end

  @impl true
  def on_timer({:ability, _index} = name, data, ctx) do
    Encounter.chain(super(name, data, ctx), ctx, fn _ctx -> :ok end) |> waves()
  end

  def on_timer({:wave, auras}, _data, ctx) do
    s = state(ctx)
    {actions, thrown} = Blades.throw(ctx, auras, :aura)
    looks = if s.throws == [], do: [{:timer, :blades, Blades.look_ms()}], else: []
    {actions ++ looks, %{s | throws: s.throws ++ List.wrap(thrown)}}
  end

  def on_timer(:blades, _data, ctx) do
    s = state(ctx)
    {actions, throws} = Blades.look(s.throws, ctx)
    more = if throws == [], do: [], else: [{:timer, :blades, Blades.look_ms()}]
    {actions ++ more, %{s | throws: throws}}
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  # (a slash that was interrupted sends no more waves)
  @impl true
  def on_interrupted(spell4_ids, ctx),
    do:
      Encounter.chain(super(spell4_ids, ctx), ctx, fn _ctx ->
        for({_ms, auras} <- @waves, do: {:cancel_timer, {:wave, auras}})
      end)

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, &over/1)

  @impl true
  def on_death(killer, ctx), do: Encounter.chain(super(killer, ctx), ctx, &over/1)

  defp over(ctx), do: {Blades.gone(state(ctx).throws), %{state(ctx) | throws: []}}

  defp waves({actions, state}) do
    slash? =
      Enum.any?(
        actions,
        &(match?({:cast, :self, @wicked_slash, _}, &1) or
            match?({:cast, :self, @wicked_slash, _, _}, &1))
      )

    {actions ++
       if(slash?, do: for({ms, auras} <- @waves, do: {:timer, {:wave, auras}, ms}), else: []),
     state}
  end
end

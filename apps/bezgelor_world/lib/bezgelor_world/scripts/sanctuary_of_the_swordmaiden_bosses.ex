defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Event do
  @moduledoc """
  Public event 166 of the Sanctuary of the Swordmaiden: Selene arrives (phase 1,
  `Scripts.Expedition.phase_actions/3`) when her escort ends; the
  placing of the third relic (objective 482) lets the map script begin the ritual, and
  reaching an area (613, 614, 615) lets it open the objectives there.
  """
  use BezgelorWorld.Script, public_event: 166

  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Scripts.Expedition

  @impl true
  def on_public_event_phase(1, ctx) do
    difficulty = if ((Context.instance(ctx) || %{})[:difficulty] || 0) == 1, do: :veteran, else: :normal
    Expedition.phase_actions(1271, 1, difficulty)
  end

  def on_public_event_phase(_phase, _ctx), do: :ok

  @impl true
  def on_objective_status(482, 3, _ctx), do: [{:signal, :map, "relics_placed", nil}]
  def on_objective_status(objective, 1, _ctx) when objective in [613, 614, 615], do: [{:signal, :map, "entered", objective}]
  def on_objective_status(_objective, _count, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.RevivalEvent do
  @moduledoc "Public event 202 (Spiritual Revival): speaking to Selene's Echo (objective 678) begins the waves, which the map script runs."
  use BezgelorWorld.Script, public_event: 202

  @impl true
  def on_objective_status(678, 1, _ctx), do: [{:signal, :map, "echo_spoken", nil}]
  def on_objective_status(_objective, _count, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Shallaos do
  @moduledoc """
  Deadringer Shallaos (Creature2 28600 / 28599): the encounter block plus the
  end of every retreat. Each shrine phase ends with an Echo (the ability fires
  `finale`); if the group does not interrupt it (`on_interrupted`), the Echo
  stuns the group and every chime detonates with Dissonant Chord (42095), the
  veteran also with Harmonic Call (63439) (reference
  https://wildstaronline-archive.fandom.com/wiki/Sanctuary_of_the_Swordmaiden).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.{Context, Encounter}

  @echo 42_027
  @harmonic_call 63_439
  @chimes [40_382, 71_125]
  @chord_ms 2_700

  @impl true
  def on_load(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[], Map.put(state(ctx), :echo_open, false)} end)

  @impl true
  def on_signal("finale", _data, ctx), do: {[{:timer, :chord, @chord_ms}], %{state(ctx) | echo_open: true}}
  def on_signal(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_timer(:chord, _data, ctx) do
    if state(ctx).echo_open do
      Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Deadringer Shallaos", mechanic: "echo", outcome: "detonated"})

      veteran = if Encounter.difficulty(ctx) == "veteran", do: [{:cast, :self, @harmonic_call, :self}], else: []
      {for(id <- @chimes, do: {:signal, {:creature_id, id}, "detonate", nil}) ++ veteran, %{state(ctx) | echo_open: false}}
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_interrupted(spell4_ids, ctx) do
    if state(ctx).echo_open and @echo in spell4_ids do
      Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Deadringer Shallaos", mechanic: "echo", outcome: "interrupted"})
      {[{:cancel_timer, :chord}], %{state(ctx) | echo_open: false}}
    else
      :ok
    end
  end

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[], %{state(ctx) | echo_open: false}} end)
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Chime do
  @moduledoc """
  Shallaos' Torine Chimes (40382 / 71125): they go their rounds in the arena; a player who
  touches one gains a stack of Resonance (42019: +damage taken for the whole
  fight) and the map script counts it (challenge 2383 "The Sound and the Fury":
  fewer than 25 stacks). A chime detonates with Dissonant Chord (42095) when
  Shallaos' Echo is not interrupted.
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.Context

  @resonance 42_019
  @chord 42_095
  @touch 2.5
  @cooldown_ms 6_000
  @poll_ms 500
  @arena {4259.54, -799.45, -3886.19}
  @shallaos [28_600, 28_599]
  # Ten rounds of about 20 m in her arena, Spline2 (derived; the archive's Chime sightings lie on them; which chime takes
  # which is a guess).
  @rounds [12_097, 12_102, 12_103, 12_104, 12_105, 12_106, 12_107, 12_108, 12_109, 12_110]
  @roam 16.0
  @points 6

  @impl true
  def on_load(ctx), do: BezgelorWorld.Script.Encounter.chain(super(ctx), ctx, fn ctx -> {[], Map.put(state(ctx), :ready_at, nil)} end)

  @impl true
  def on_add_to_map(ctx) do
    guid = Context.owner(ctx).guid
    points = round_of(Enum.at(@rounds, rem(guid, length(@rounds)))) || ring(ctx)

    [{:set_flags, :self, %{passive: true}}, {:patrol, :self, points, speed: 3.0, mode: :cyclic}, {:timer, :poll, @poll_ms}]
  end

  # The corners of a way: the first and the last two nodes repeat its other ones.
  defp round_of(spline) do
    case BezgelorData.Store.get_spline(spline) do
      {:ok, %{nodes: [_, a, b, c, d | _]}} -> for n <- [a, b, c, d], do: {n.position0, n.position1, n.position2}
      _ -> nil
    end
  end

  # Without the client's tables: a ring around Shallaos (the chimes are spawned around him), or the arena's anchor.
  defp ring(ctx) do
    {cx, cy, cz} =
      case Enum.find_value(@shallaos, &List.first(Context.creatures(ctx, &1))) do
        %{position: position} -> position
        nil -> @arena
      end

    for i <- 0..(@points - 1) do
      a = 2 * :math.pi() * i / @points
      {cx + @roam * :math.cos(a), cy, cz + @roam * :math.sin(a)}
    end
  end

  @impl true
  def on_timer(:poll, _data, ctx) do
    case Context.owner(ctx) do
      %{position: position, alive?: true} = me ->
        s = state(ctx)
        now = Context.now(ctx)

        case if(s.ready_at == nil or now >= s.ready_at, do: Enum.filter(Context.players_in_range(ctx, position, @touch), & &1.alive?), else: []) do
          [player | _] ->
            {[{:apply_aura, player.guid, @resonance, me.guid}, {:signal, :map, "resonance", player.guid}, {:timer, :poll, @poll_ms}],
             %{s | ready_at: now + @cooldown_ms}}

          [] ->
            [{:timer, :poll, @poll_ms}]
        end

      _ ->
        :ok
    end
  end

  def on_timer(:gone, _data, _ctx), do: [{:despawn, :self}]
  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_signal("detonate", _data, _ctx), do: [{:cast, :self, @chord, :self}, {:timer, :gone, 3_000}]
  def on_signal(name, data, ctx), do: super(name, data, ctx)
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.TrashChime do
  @moduledoc """
  The Chimes that hang in rows on the Approach (52378 / 71126 "Basepop - Chime"): they do nothing by themselves; who hits
  one takes Percussion (54613) and a stack of Resonance (54609: more damage taken for 30 s). Their "Percussion Chime"
  (54612, derived) is a proc of both on damage taken (trigger 16), at most once in 500 ms; that its two targets are the
  attacker is a guess. That they hover is the model's own standing animation.
  """
  use BezgelorWorld.Script, creature: [52_378, 71_126]

  alias BezgelorWorld.Script.Context

  @resonance 54_609
  @percussion 54_613
  @window_ms 500

  @impl true
  def on_load(_ctx), do: {[], %{rung_at: nil}}

  @impl true
  def on_add_to_map(_ctx), do: [{:set_flags, :self, %{passive: true, stationary: true}}, {:auto_attack, :self, false}]

  @impl true
  def on_damaged(attacker, amount, ctx) do
    now = Context.now(ctx)
    %{rung_at: rung_at} = ctx.state

    if amount > 0 and Context.player(ctx, attacker) != nil and (rung_at == nil or now - rung_at >= @window_ms) do
      {[{:apply_aura, attacker, @resonance, Context.owner(ctx).guid}, {:cast, :self, @percussion, attacker}], %{rung_at: now}}
    else
      :ok
    end
  end
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.FlameTotem do
  @moduledoc """
  The Torine Totems of Flame (43173) in the Temple of the Life-Speaker: from the start they breathe fire and turn round and
  round, out of any fight (retail videos: https://youtu.be/GraHN30eqZ8?t=533, https://youtu.be/nH_xsLjS108?t=538).

  The fire is Righteous Fire (43610, derived): a cone of 15 m and 35 degrees whose Damage row ticks every 0.5 s until it is
  removed. Its Proxy, Bring Forth the Flames (43608), is a ForcedMove of no distance (kind 5) that turns the totem dataBits08
  times in dataBits03 ms: 18,000 turns in 180,000 s, one in 10 s (the reading of Gromka's totems in Protogames Academy; the
  videos show about that). Which way round, and that all turn the same way, is a guess, and so is the place each starts from
  (its spawn's facing).

  The cone is cast once and held on, its damage where the totem then faces, as Gromka's; the script turns the totem a
  step every half second, so the ForcedMove row itself moves nothing (`scripted_moves`). It is lit when a player first
  comes near, and ends with the totem (objective 499 destroys it).
  """
  use BezgelorWorld.Script, creature: 43_173

  alias BezgelorWorld.Script.{Context, SpellRows}

  @righteous_fire 43_610
  @turning 43_608
  @forced_move 3
  @tick_ms 500
  @near 120.0
  @idle_ms 1_000

  @impl true
  def on_load(_ctx), do: {[], %{lit: false}}

  @impl true
  def on_add_to_map(_ctx) do
    [
      {:set_flags, :self, %{passive: true, stationary: true, scripted_moves: [@turning]}},
      {:auto_attack, :self, false},
      {:timer, :burn, @idle_ms}
    ]
  end

  @impl true
  def on_timer(:burn, _data, ctx) do
    me = Context.owner(ctx)

    cond do
      # (destroyed: it dies or is gone)
      not match?(%{alive?: true}, me) ->
        :ok

      Context.players_in_range(ctx, me.position, @near) == [] ->
        [{:timer, :burn, @idle_ms}]

      true ->
        light = if ctx.state.lit, do: [], else: [{:cast, :self, @righteous_fire, :self, repeat_ms: @tick_ms, quiet_repeats: true}]
        {light ++ [{:turn, :self, step(), @tick_ms}, {:timer, :burn, @tick_ms}], %{ctx.state | lit: true}}
    end
  end

  defp step do
    [%{dataBits03: ms} = row | _] = SpellRows.rows(@turning, @forced_move)
    2 * :math.pi() * SpellRows.float(row[:dataBits08]) * @tick_ms / ms
  end
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.ReverberationUnit do
  @moduledoc """
  A shrine's Reverberation unit (40434): casts the cone wave (42042: 28 m, 60 degrees, a
  15 s channel) at a player and goes. The shrines are unassigned anchors (guess).
  """
  use BezgelorWorld.Script, creature: 40_434

  alias BezgelorWorld.Script.Context

  @wave 42_042
  @wave_ms 15_500

  @impl true
  def on_add_to_map(ctx) do
    case Enum.filter(Context.players(ctx), & &1.alive?) do
      [] ->
        [{:despawn, :self}]

      players ->
        target = Enum.random(players)

        [
          {:set_flags, :self, %{passive: true, stationary: true, invulnerable: true}},
          {:auto_attack, :self, false},
          {:cast, :self, @wave, target.guid},
          {:timer, :gone, @wave_ms}
        ]
    end
  end

  @impl true
  def on_timer(:gone, _data, _ctx), do: [{:despawn, :self}]
  def on_timer(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Ondu do
  @moduledoc """
  Ondu Lifeweaver (28721 / 28720): the encounter block plus the Blight Totem and, on veteran, the three
  totems that strengthen him. The order and the times are read off six recorded runs after free-to-play
  (docs/design/designed-values.md names them).

  **Creeping Blight.** At 90, 60 and 30% health he is due one Creeping Blight (43371, 25 s). He finishes what
  he is casting (or his Moment of Opportunity), starts it no sooner than 3 s after the last, runs to the
  Blight Totem at the back of the room (WL 33020) and casts it there. Corrupting Shout (43372) hits
  everyone, they are pulled to the five places before him (WL 35397..35401), and all but one are rooted
  (Blight Grasp 42436). That one radiates with power (Blight Shield 42656: a large absorb, half as fast
  again) and runs over the Blight Bombs (script BlightBomb) that come from the entrance on seven lanes,
  before they reach the group. He can be hurt all the while, but not interrupted.

  **Totems (veteran).** 5 s after a Creeping Blight a totem rises in its corner for 30 s and casts at him,
  then the next, a random one of three; a phase of the block for each:

    * `life` (56813): Life Weave (42828, 5 s, heals 25%), to be interrupted;
    * `fury` (56815): Blight Fury (42827, slow at first and twice the damage), nothing but swings and
      Ensnaring Rile (63329);
    * `resilience` (56814): Vitara's Resilience (42829, no interrupt), Plague Smash after Plague Smash.

  A totem that is killed takes what it gave with it (script OnduTotem sends `totem_down`). Normal has none:
  "No longer requires players to attack and kill the totems that spawn" (Reloaded, 2015-09-29), and no
  normal run shows one.
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorProtocol.Packets.World.ServerStoryPanelCustomShow
  alias BezgelorWorld.Script.{Context, Encounter}

  @blight 43_371
  @shout 43_372
  @grasp 42_436
  @shield 42_656

  # WorldLocation2 33020: where he casts it.
  @totem_spot {4007.89, -773.21, -2563.09}
  # WorldLocation2 35397..35401, an arc some 10 m before him: a place for each of the group.
  @group_spots [
    {4017.89, -773.21, -2564.63},
    {4016.83, -773.21, -2557.27},
    {4015.23, -773.32, -2569.77},
    {4013.26, -773.21, -2552.11},
    {4011.92, -773.21, -2575.06}
  ]
  @thresholds [90, 60, 30]
  @gap_ms 3_000
  @retry_ms 250
  @run_speed 10.0
  @reach 100.0
  @cast_ms 25_000
  @pull_ms 1_000
  @radiate_ms 1_300

  # The lanes of the bombs, in degrees about the place he casts at (0 is east, positive south).
  @lanes [-27.7, -18.1, -9.9, 0.1, 8.4, 16.1, 23.5]
  @lane_length 82.0
  @bomb_first_ms 1_000
  @bomb_every_ms 1_000
  @bombs_per_blight 14

  @totem_after_ms 5_000
  @totem_ms 30_000
  # kind => {Creature2, its corner (WorldLocation2 33719, 33721, 34247), what it casts at him}
  @totems %{
    life: {56_813, {3983.02, -772.59, -2585.02}, 42_914},
    fury: {56_815, {4021.1, -771.53, -2496.35}, 42_827},
    resilience: {56_814, {4070.72, -772.46, -2608.78}, 42_829}
  }
  @kinds Map.keys(@totems)

  @radiates 403_673
  @becomes %{fury: 382_512, resilience: 393_789}

  @idle %{radiant: nil, blights: 0, due: false, blight: nil, blight_ended: nil, bombs: 0, totem: nil}

  @impl true
  def on_load(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[], Map.merge(state(ctx), @idle)} end)

  @impl true
  def on_enter_combat(target, ctx), do: Encounter.chain(super(target, ctx), ctx, fn ctx -> {[], Map.merge(state(ctx), @idle)} end)

  @impl true
  def on_damaged(attacker, amount, ctx), do: Encounter.chain(super(attacker, amount, ctx), ctx, &due/1)

  @impl true
  def on_signal("totem_down", data, ctx) do
    kind = (data || %{})[:kind]

    case state(ctx) do
      %{totem: ^kind} = s when kind != nil ->
        {[{:despawn, {:alive, {:spawned, :totem}}} | buffs_gone()] ++ armor(ctx, %{s | totem: nil}), %{s | totem: nil}}
        |> Encounter.chain(ctx, &if(s.blight, do: :ok, else: phase("fight", &1)))

      _ ->
        :ok
    end
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)

  # A Creeping Blight is due: as soon as he is free, and no sooner than 3 s after the last.
  @impl true
  def on_timer(:blight, _data, ctx) do
    s = state(ctx)

    cond do
      s.phase == nil or not s.due -> :ok
      Encounter.busy?(ctx) or too_soon?(s, ctx) -> [{:timer, :blight, @retry_ms}]
      true -> Encounter.chain(phase("blight", ctx), ctx, &run_back/1)
    end
  end

  def on_timer(:channel, _data, ctx) do
    s = state(ctx)

    case s.blight && group(ctx) do
      nil ->
        :ok

      players ->
        pulled =
          for {p, i} <- Enum.with_index(players) do
            spot = Enum.at(@group_spots, rem(i, length(@group_spots)))
            [{:apply_aura, p.guid, @shout, :self, keep_cast: true}, {:push, p.guid, spot, flight: %{ms: @pull_ms, height: 2.0}}]
          end

        # (the script does what the spell's proxies do, at the times the recordings show: the cast is its bar and visuals)
        {[{:set_interrupt_armor, :self, -1}, {:cast, :self, @blight, :self, visual_only: true} | List.flatten(pulled)] ++
           [{:timer, :radiate, @radiate_ms}, {:timer, :bomb, @bomb_first_ms}, {:timer, :blight_over, @cast_ms}],
         %{s | blight: :cast, bombs: @bombs_per_blight}}
    end
  end

  def on_timer(:radiate, _data, ctx) do
    s = state(ctx)

    case s.blight && group(ctx) do
      none when none in [nil, []] ->
        :ok

      players ->
        radiant = Enum.random(players)

        Bezgelor.Events.emit(:encounter_mechanic, %{character_id: radiant.character_id, name: "Ondu Lifeweaver", mechanic: "creeping_blight", outcome: "radiant"})

        roots = for p <- players, p.guid != radiant.guid, do: {:apply_aura, p.guid, @grasp, :self, keep_cast: true}
        actor = ServerStoryPanelCustomShow.player_actor(radiant, "Absorb_Target")

        {[{:apply_aura, radiant.guid, @shield, :self, keep_cast: true, absorb: true}, {:packet, :players, ServerStoryPanelCustomShow.new(:urgent, @radiates, actors: [actor])} | roots],
         %{s | radiant: radiant.guid}}
    end
  end

  def on_timer(:bomb, _data, ctx) do
    s = state(ctx)

    if s.blight && s.bombs > 0 do
      {id, level} = if veteran?(ctx), do: {70_969, 50}, else: {41_369, 40}
      {[{:spawn, id, lane(Enum.random(@lanes)), tag: :bombs, faction: 978, level: level, experience: false}, {:timer, :bomb, @bomb_every_ms}], %{s | bombs: s.bombs - 1}}
    end
  end

  def on_timer(:blight_over, _data, ctx) do
    s = %{state(ctx) | radiant: nil, blight: nil, blight_ended: now(ctx), bombs: 0, totem: nil}

    actions =
      players_free() ++
        buffs_gone() ++
        [
          {:cancel_timer, :totem_over},
          {:despawn, {:spawned, :bombs}},
          {:despawn, {:spawned, :totem}},
          {:hold, :self, 0},
          {:set_flags, :self, %{stationary: false}},
          {:auto_attack, :self, args(ctx).auto_attack},
          {:set_interrupt_armor, :self, args(ctx).interrupt_armor}
        ] ++ if(veteran?(ctx), do: [{:timer, :totem, @totem_after_ms}], else: [])

    {actions, s}
    |> Encounter.chain(ctx, &phase("fight", &1))
    |> Encounter.chain(ctx, &due/1)
  end

  def on_timer(:totem, previous, ctx) do
    s = state(ctx)

    if s.phase != nil and s.blight == nil do
      kind = Enum.random(List.delete(@kinds, previous))
      {id, corner, buff} = @totems[kind]

      rises = [
        {:spawn, id, corner, tag: :totem, faction: 978, level: 50, experience: false},
        {:apply_aura, :self, buff, {:spawned, :totem}},
        {:timer, :totem_over, @totem_ms}
      ]

      s = %{s | totem: kind}
      Encounter.chain({rises ++ said(@becomes[kind]) ++ armor(ctx, s), s}, ctx, &phase(Atom.to_string(kind), &1))
    end
  end

  def on_timer(:totem_over, _data, ctx) do
    s = state(ctx)
    gone = [{:despawn, {:spawned, :totem}} | buffs_gone()]
    left = %{s | totem: nil}

    cond do
      s.phase == nil -> :ok
      # (during a Creeping Blight none follows: the next comes after it)
      s.blight -> {gone, left}
      true -> {gone ++ armor(ctx, left), left} |> Encounter.chain(ctx, &on_timer(:totem, s.totem, &1))
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, &over/1)

  @impl true
  def on_death(killer, ctx), do: Encounter.chain(super(killer, ctx), ctx, &over/1)

  defp over(ctx), do: {players_free() ++ buffs_gone() ++ [{:despawn, {:spawned, :bombs}}, {:despawn, {:spawned, :totem}}], Map.merge(state(ctx), @idle)}

  # As many as the thresholds his health has passed; one at a time.
  defp due(ctx) do
    s = state(ctx)
    %{health_pct: pct, alive?: alive?} = Context.owner(ctx) || %{health_pct: 100, alive?: false}

    if s.phase != nil and alive? and not s.due and s.blight == nil and Enum.count(@thresholds, &(pct <= &1)) > s.blights,
      do: {[{:timer, :blight, 0}], %{s | due: true}},
      else: :ok
  end

  defp too_soon?(%{blight_ended: nil}, _ctx), do: false
  defp too_soon?(%{blight_ended: at}, ctx), do: now(ctx) - at < @gap_ms

  defp run_back(ctx) do
    s = state(ctx)
    ms = round(Context.distance(Context.owner(ctx).position, @totem_spot) / @run_speed * 1_000)

    # (held as in a cast, so that he runs there and not after his target)
    {[
       {:cancel_timer, :totem},
       {:set_flags, :self, %{stationary: true}},
       {:auto_attack, :self, false},
       {:hold, :self, ms + 200},
       {:move_to, :self, @totem_spot, @run_speed},
       {:timer, :channel, ms + 100}
     ],
     %{s | due: false, blight: :running, blights: s.blights + 1}}
  end

  defp group(ctx), do: ctx |> Context.players_in_range(Context.owner(ctx).position, @reach) |> Enum.filter(& &1.alive?)

  defp lane(degrees) do
    {x, y, z} = @totem_spot
    a = degrees * :math.pi() / 180
    {x + @lane_length * :math.cos(a), y, z + @lane_length * :math.sin(a)}
  end

  # (by the creature: 28720 is the veteran's)
  defp veteran?(ctx), do: Map.get(args(ctx), :difficulty) == "veteran"

  defp phase(id, ctx), do: Encounter.on_signal(:phase, id, ctx)

  # His interrupt armor: none gets through while he is resilient.
  defp armor(ctx, %{blight: nil, totem: totem}),
    do: [{:set_interrupt_armor, :self, if(totem == :resilience, do: -1, else: args(ctx).interrupt_armor)}]

  defp armor(_ctx, _s), do: []

  defp players_free, do: [{:remove_aura, :players, @grasp}, {:remove_aura, :players, @shield}]
  defp buffs_gone, do: for({_kind, {_id, _at, buff}} <- @totems, do: {:remove_aura, :self, buff})

  defp said(nil), do: []
  defp said(text), do: [{:packet, :players, ServerStoryPanelCustomShow.new(:urgent, text)}]
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.BlightBomb do
  @moduledoc """
  Ondu's Blight Bombs (41369 / 70969): they run from the entrance to where Ondu casts and explode
  (42442, 7 m) at the first player within the 5 m of their detection aura (42652). On veteran the
  explosion takes twice a player's health, but for the one who carries the Blight Shield.
  """
  use BezgelorWorld.Script, creature: [41_369, 70_969]

  alias BezgelorWorld.Script.Context

  @explosion 42_442
  @detection 42_652
  @ondu [28_721, 28_720]
  @touch 5.0
  @speed 4.0
  @poll_ms 250

  @impl true
  def on_add_to_map(ctx) do
    base = [
      {:set_flags, :self, %{passive: true}},
      {:auto_attack, :self, false},
      # (its circle on the ground; the script finds who is in it)
      {:cast, :self, @detection, :self, visual_only: true, keep_aura_open: true},
      {:timer, :poll, @poll_ms}
    ]

    case Enum.find_value(@ondu, &List.first(Context.creatures(ctx, &1))) do
      %{position: position} -> base ++ [{:move_to, :self, position, @speed}]
      nil -> base
    end
  end

  @impl true
  def on_timer(:poll, _data, ctx) do
    case Context.owner(ctx) do
      %{position: position, alive?: true} ->
        if Enum.any?(Context.players_in_range(ctx, position, @touch), & &1.alive?),
          do: [{:stop, :self}, {:cast, :self, @explosion, :self}, {:timer, :gone, 1_000}],
          else: [{:timer, :poll, @poll_ms}]

      _ ->
        :ok
    end
  end

  def on_timer(:gone, _data, _ctx), do: [{:despawn, :self}]
  def on_timer(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.OnduTotem do
  @moduledoc """
  Ondu's veteran totems of Life (56813), Resilience (56814) and Fury (56815): killing one ends what it
  gives him (`totem_down`).
  """
  use BezgelorWorld.Script, creature: [56_813, 56_814, 56_815]

  @kinds %{56_813 => :life, 56_814 => :resilience, 56_815 => :fury}

  @impl true
  def on_add_to_map(_ctx), do: [{:set_flags, :self, %{passive: true, stationary: true}}, {:auto_attack, :self, false}]

  @impl true
  def on_death(_killer, ctx) do
    case BezgelorWorld.Script.Context.owner(ctx) do
      %{creature_id: id} -> [{:signal, {:creature_id, 28_720}, "totem_down", %{kind: @kinds[id]}}]
      _ -> :ok
    end
  end
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.MoldwoodGrowth do
  @moduledoc """
  Skash's eggs (Moldwood Growth 40436 / 70950, from Corruption Siphon): an egg that is
  not killed in 12 s hatches a Gaze of the Moldwood (40402 / 40404) that casts Death
  Gaze (42056 / 63466, a 20 m cone).
  """
  use BezgelorWorld.Script, creature: [40_436, 70_950]

  alias BezgelorWorld.Script.Context

  @hatch_ms 12_000

  @impl true
  def on_add_to_map(_ctx), do: [{:set_flags, :self, %{passive: true, stationary: true}}, {:auto_attack, :self, false}, {:timer, :hatch, @hatch_ms}]

  @impl true
  def on_timer(:hatch, _data, ctx) do
    case Context.owner(ctx) do
      %{alive?: true, position: position, creature_id: id, level: level} ->
        gaze = if id == 70_950, do: 40_404, else: 40_402
        Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Moldwood Overlord Skash", mechanic: "egg", outcome: "hatched"})
        # (its egg brings it, not Skash, and he lays eggs as long as the fight lasts: no experience)
        [{:spawn, gaze, position, tag: :gazes, aggro: true, faction: 978, level: level, experience: false}, {:despawn, :self}]

      _ ->
        :ok
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Rayna do
  @moduledoc """
  Rayna Darkspeaker (28733 / 28732): the encounter block plus the geysers of each
  Molten Wave (`geysers`): "unavoidable, everyone to about 10% health" (reference
  https://wildstaronline-archive.fandom.com/wiki/Sanctuary_of_the_Swordmaiden); Flame
  Geyser 42125's own damage is a few percent, so the script takes the rest (designed).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.Context

  @left_pct 0.10

  @impl true
  def on_signal("geysers", _data, ctx) do
    Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Rayna Darkspeaker", mechanic: "molten_wave", outcome: "geysers"})

    for p <- Context.players(ctx), p.alive?, is_integer(p.health), p.health > 1 do
      {:hurt, p.guid, max(trunc(p.health * (1 - @left_pct)), 0), ctx.owner}
    end
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Selene do
  @moduledoc """
  Spiritmother Selene the Corrupted (28735 / 28736): the encounter block plus the
  dark. While the room is dark (`dark` signals from the phases: Shadow Meld, the
  Effigy phases, Blackout) two light zones (Luminous Sanctuary Target 41157, 6 m)
  stand on the floor and move every 10 s (one in the Blackout phase); a player
  outside every light loses 2% of their health every 2 s (designed: Creeping
  Shadows 42433 has no damage of its own in the table).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.{Context, Encounter}

  @light 41_157
  @sanctuary 56_010
  @light_reach 6.5
  @tick_ms 2_000
  @shift_ms 10_000
  @damage_pct 0.02
  @lights [
    {4237.9, -784.2, -3367.1},
    {4227.8, -784.1, -3378.8},
    {4252.8, -784.2, -3367.6},
    {4267.3, -784.2, -3370.5},
    {4273.6, -784.1, -3359.2},
    {4266.7, -784.1, -3348.8},
    {4255.4, -784.2, -3351.6},
    {4243.9, -784.2, -3336.8},
    {4258.0, -784.2, -3337.0},
    {4231.2, -784.2, -3343.6},
    {4217.7, -784.2, -3337.8},
    {4234.6, -783.7, -3326.7}
  ]

  @impl true
  def on_load(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[], Map.put(state(ctx), :dark, false)} end)

  @impl true
  def on_signal("dark", data, ctx) do
    on? = Map.get(data || %{}, "on", Map.get(data || %{}, :on))
    s = state(ctx)

    cond do
      on? == true and not s.dark ->
        {[{:timer, :lights, 100}, {:timer, :darkness, @tick_ms}], %{s | dark: true}}

      on? == true ->
        :ok

      true ->
        {[{:cancel_timer, :lights}, {:cancel_timer, :darkness}, {:despawn, {:spawned, :lights}}], %{s | dark: false}}
    end
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_timer(:lights, _data, ctx) do
    s = state(ctx)

    if s.dark do
      count = if s.phase == "b5", do: 1, else: 2
      level = if Encounter.difficulty(ctx) == "veteran", do: 50, else: 40

      spawns = for point <- Enum.take_random(@lights, count), do: {:spawn, @light, point, tag: :lights, faction: 1132, level: level}

      [{:despawn, {:spawned, :lights}}] ++
        spawns ++
        [
          {:set_flags, {:spawned, :lights}, %{passive: true, stationary: true, invulnerable: true}},
          {:auto_attack, {:spawned, :lights}, false},
          {:cast, {:spawned, :lights}, @sanctuary, {:spawned, :lights}},
          {:timer, :lights, @shift_ms}
        ]
    end
  end

  def on_timer(:darkness, _data, ctx) do
    s = state(ctx)

    if s.dark do
      lights = for guid <- Context.spawned(ctx, :lights), %{position: p} <- [Context.creature(ctx, guid)], do: p

      burn =
        for p <- Context.players(ctx),
            p.alive?,
            is_integer(p.max_health),
            Enum.all?(lights, &(Context.distance(&1, p.position) > @light_reach)) do
          {:hurt, p.guid, max(trunc(p.max_health * @damage_pct), 1), ctx.owner}
        end

      burn ++ [{:timer, :darkness, @tick_ms}]
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[], %{state(ctx) | dark: false}} end)

  @impl true
  def on_death(killer, ctx), do: Encounter.chain(super(killer, ctx), ctx, fn ctx -> {[], %{state(ctx) | dark: false}} end)
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Effigy do
  @moduledoc """
  Selene's Darkness Effigies (41238 / 56936): they cast Lights Out! fast and
  teleport; killing or interrupting one answers the "Lights Out!" of challenge 2387
  (`effigy_down` to the map script).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.Encounter

  @points [
    {4259.8, -784.1, -3313.4},
    {4245.5, -784.2, -3311.1},
    {4230.9, -783.5, -3308.7},
    {4218.5, -783.9, -3312.1},
    {4222.4, -782.2, -3324.8}
  ]
  @blink_ms 7_000

  @impl true
  def on_add_to_map(_ctx), do: [{:timer, :blink, @blink_ms}]

  @impl true
  def on_timer(:blink, _data, _ctx), do: [{:move_to, :self, Enum.random(@points), 25.0}, {:timer, :blink, @blink_ms}]
  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_interrupted(_spell4_ids, _ctx), do: [{:signal, :map, "effigy_down", %{by: :interrupt}}]

  @impl true
  def on_death(killer, ctx), do: Encounter.chain(super(killer, ctx), ctx, fn _ctx -> [{:signal, :map, "effigy_down", %{by: :kill}}] end)
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Summons do
  @moduledoc """
  The creatures the minibosses' spells call: a scripted creature's SummonCreature rows are its script's to place
  (`BezgelorWorld.Zone.Summons`), so the three minibosses read theirs from the client's table here: which creature, how
  many, how far off and in which direction (derived, `BezgelorWorld.Spell.Summons`).
  """

  alias BezgelorWorld.Script.{Context, Encounter, SpellRows}
  alias BezgelorWorld.Spell.{CastMethod, Summons}

  @doc """
  The `{:spawn, ...}` actions of `spell4_id`'s SummonCreature rows in its `pulse` (nil: every row), round the unit at
  `centre` (the owner without one), on the owner's faction and level, with `opts` (a `tag:`, `aggro:`) added.
  """
  def spawns(ctx, spell4_id, pulse, opts, centre \\ nil) do
    difficulty = if Encounter.difficulty(ctx) == "veteran", do: 1, else: 0

    case Context.owner(ctx) do
      %{position: {_, _, _} = position} = me ->
        caster = %{guid: me.guid, position: position, rotation: Map.get(me, :rotation) || {0.0, 0.0, 0.0}}
        at = %{position: centre || position}

        for row <- SpellRows.rows(spell4_id, Summons.type(), difficulty),
            pulse == nil or CastMethod.in_phase?(row, pulse),
            summon = Summons.summon(row, at, caster, %{id: spell4_id}),
            spot <- Summons.positions(summon) do
          {:spawn, summon.creature_id, spot, [faction: me.faction, level: me.level, experience: false] ++ opts}
        end

      _ ->
        []
    end
  end
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Guardian do
  @moduledoc """
  Lifeweaver Guardian (28774 / 28775): the encounter block plus the Bramble Traps of Nature's Fury. Its blow (43489)
  casts "Bramble Trap" 43549, whose nine rows put the traps (43822): three 15 m off, six 20 to 30 m off, for 15 s
  (derived; the ring shows at https://youtu.be/5E-aCD8zy0k?t=1923). They are gone with it (guess).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.Encounter
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Summons

  @traps 43_549

  @impl true
  def on_spell_hit(@traps, _hit, ctx), do: Summons.spawns(ctx, @traps, nil, tag: :traps)
  def on_spell_hit(_spell4_id, _hit, _ctx), do: :ok

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, &gone/1)

  @impl true
  def on_death(killer, ctx), do: Encounter.chain(super(killer, ctx), ctx, &gone/1)

  defp gone(ctx), do: {[{:despawn, {:spawned, :traps}}], state(ctx)}
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.BrambleTrap do
  @moduledoc """
  The Lifeweaver Guardian's Bramble Trap (43822): who touches it is encaged (43539: stunned and rooted for 7 s, derived)
  and the trap closes; it is gone 8 s later (the spell's DespawnUnit row), or 15 s after it came (the summon's
  duration). The spell holds only while its caster lives (persistence prerequisite 22), so a trap that is destroyed lets
  its captive go. How near is a touch is a guess.
  """
  use BezgelorWorld.Script, creature: 43_822

  alias BezgelorWorld.Script.Context

  @encage 43_539
  @touch 2.0
  @poll_ms 250
  @life_ms 15_000
  @closed_ms 8_000

  @impl true
  def on_load(_ctx), do: {[], %{captive: nil}}

  @impl true
  def on_add_to_map(_ctx) do
    [
      {:set_flags, :self, %{passive: true, stationary: true, never_fights: true}},
      {:auto_attack, :self, false},
      {:timer, :poll, @poll_ms},
      {:timer, :gone, @life_ms}
    ]
  end

  @impl true
  def on_timer(:poll, _data, ctx) do
    with %{alive?: true, position: position} <- Context.owner(ctx) do
      case Enum.filter(Context.players_in_range(ctx, position, @touch), & &1.alive?) do
        [] ->
          [{:timer, :poll, @poll_ms}]

        players ->
          %{guid: guid} = Enum.min_by(players, &Context.distance(&1.position, position))
          {[{:cancel_timer, :gone}, {:cast, :self, @encage, guid}, {:timer, :gone, @closed_ms}], %{ctx.state | captive: guid}}
      end
    else
      _ -> :ok
    end
  end

  def on_timer(:gone, _data, ctx), do: free(ctx) ++ [{:despawn, :self}]
  def on_timer(_name, _data, _ctx), do: :ok

  @impl true
  def on_death(_killer, ctx), do: free(ctx)

  defp free(%{state: %{captive: nil}}), do: []
  defp free(%{state: %{captive: guid}}), do: [{:remove_aura, guid, @encage}]
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Demon do
  @moduledoc """
  Flame-Crazed Demon (29254 / 29255): the encounter block plus his Flamespawns (32199). Conjure Flames (43494) calls
  five, 20 m round him; on veteran the ring of fire of an Eruption (63492: 25 to 60 m) calls five round each player it
  finds there, so whoever stands far from him brings them (derived; https://youtu.be/nH_xsLjS108?t=502 and t=516). Both
  spells carry channel columns, but neither is a channel (castMethod Normal): each goes off once
  (`BezgelorWorld.Spell.CastMethod`). They are gone with him (guess), and so is the tank's Consuming Flames (63486),
  which lasts as long as the fight (derived).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.{Context, Encounter}
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Summons

  @conjure 43_494
  @ring 63_492
  @consuming 63_486
  @opts [tag: :flamespawns, aggro: true]

  @impl true
  def on_spell_hit(@conjure, _hit, ctx), do: Summons.spawns(ctx, @conjure, nil, @opts)

  def on_spell_hit(@ring, hit, ctx) do
    for guid <- hit, %{alive?: true, position: position} <- [Context.player(ctx, guid)], spawn <- Summons.spawns(ctx, @ring, nil, @opts, position), do: spawn
  end

  def on_spell_hit(_spell4_id, _hit, _ctx), do: :ok

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, &gone/1)

  @impl true
  def on_death(killer, ctx), do: Encounter.chain(super(killer, ctx), ctx, &gone/1)

  defp gone(ctx), do: {[{:despawn, {:spawned, :flamespawns}}, {:remove_aura, :players, @consuming}], state(ctx)}
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Flamespawn do
  @moduledoc """
  The Flame-Crazed Demon's Flamespawn (32199): it runs at the player nearest to it and explodes when it is there (35788:
  1.5 s cast, 5 m, 30% of maximum health, on veteran 120%, knockdown; its last row kills it, derived). Destroyed before
  that, it does nothing. Whom it runs at, from how near it explodes, and that it burns out after 20 s without reaching
  anyone, are guesses.
  """
  use BezgelorWorld.Script, creature: 32_199

  alias BezgelorWorld.Script.Context

  @explosion 35_788
  @near 3.5
  @sight 60.0
  @poll_ms 250
  @life_ms 20_000
  # its cast, the blow a second later (its second phase) and its own death half a second after that
  @burnt_ms 3_500

  @impl true
  def on_add_to_map(_ctx) do
    # (`attack_range`: it never swings, and would stop at the reach of its model's attack)
    [
      {:set_flags, :self, %{attack_range: 2.0}},
      {:auto_attack, :self, false},
      {:timer, :hunt, 0},
      {:timer, :poll, @poll_ms},
      {:timer, :gone, @life_ms}
    ]
  end

  @impl true
  def on_timer(:hunt, _data, ctx) do
    with %{alive?: true, position: position} <- Context.owner(ctx),
         [_ | _] = players <- Enum.filter(Context.players_in_range(ctx, position, @sight), & &1.alive?) do
      %{guid: guid} = Enum.min_by(players, &Context.distance(&1.position, position))
      [{:fixate, :self, guid, @life_ms}]
    else
      _ -> :ok
    end
  end

  def on_timer(:poll, _data, ctx) do
    with %{alive?: true, position: position} <- Context.owner(ctx) do
      if Enum.any?(Context.players_in_range(ctx, position, @near), & &1.alive?) do
        [
          {:cancel_timer, :gone},
          {:set_flags, :self, %{stationary: true}},
          {:stop, :self},
          {:cast, :self, @explosion, :self},
          {:timer, :gone, @burnt_ms}
        ]
      else
        [{:timer, :poll, @poll_ms}]
      end
    else
      _ -> :ok
    end
  end

  def on_timer(:gone, _data, _ctx), do: [{:despawn, :self}]
  def on_timer(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Ravager do
  @moduledoc """
  Elder Moldwood Ravager (29198 / 29199): the encounter block plus the Blighted Moldwood Peeps of Call of Darkness
  (43310): one with each of its ten pulses, so an interrupt stops the rest (derived), and on veteran the hold of
  Immobilizing Corruption (63422) on whoever the last blow of Ravage (63421) hits (that it is the last is a guess: on
  normal the last knocks down). The Peeps are gone when it resets.
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.Encounter
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Summons

  @call 43_310
  @ravage 63_421
  @hold 63_422
  @last_blow 2

  @impl true
  def on_load(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[], Map.put(state(ctx), :pulse, 0)} end)

  @impl true
  def on_timer({:ability, _index} = name, data, ctx) do
    case super(name, data, ctx) do
      {actions, state} -> begin(actions, state)
      actions when is_list(actions) -> begin(actions, state(ctx))
      other -> other
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  # (a new cast counts its pulses anew)
  defp begin(actions, state) do
    if Enum.any?(actions, &match?({:cast, :self, spell, _} when spell in [@call, @ravage], &1)),
      do: {actions, %{state | pulse: 0}},
      else: {actions, state}
  end

  @impl true
  def on_spell_hit(@call, _hit, ctx) do
    s = state(ctx)
    {Summons.spawns(ctx, @call, s.pulse, tag: :peeps, aggro: true), %{s | pulse: s.pulse + 1}}
  end

  def on_spell_hit(@ravage, hit, ctx) do
    s = state(ctx)
    hold = if s.pulse == @last_blow, do: for(guid <- hit, do: {:apply_aura, guid, @hold, ctx.owner, keep_cast: true}), else: []
    {hold, %{s | pulse: s.pulse + 1}}
  end

  def on_spell_hit(_spell4_id, _hit, _ctx), do: :ok

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[{:despawn, {:spawned, :peeps}}], %{state(ctx) | pulse: 0}} end)
end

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
  Ondu Lifeweaver (28721 / 28720): the encounter block plus the Blight Totem
  phase. At each phase change into `r1` / `r2` the block signals `root`: his
  Creeping Blight (43371, 25 s) roots the group with Blight Grasp (42436) except
  one player, who is Radiating with Power (Blight Shield 42656: big absorb, faster)
  and must run into the Blight Bombs (41369 / 70969) that come in from the
  entrance every 4 s before they reach the rooted group (script BlightBomb).
  `unroot` lifts it. Veteran totems (56813..56815) that die stop their ability
  (script OnduTotem sends `totem_down`). Reference
  https://wildstaronline-archive.fandom.com/wiki/Sanctuary_of_the_Swordmaiden;
  the bomb behaviour is our design (docs/design/designed-values.md).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.{Context, Encounter}

  @grasp 42_436
  @shield 42_656
  @entrance {4070.7, -772.5, -2608.8}
  @bomb_every_ms 4_000
  @bombs_per_root 6
  @abilities %{life: "Life Weave", fury: "Blight Fury", shield: "Vitara's Resilience"}

  @impl true
  def on_load(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[], Map.merge(state(ctx), %{radiant: nil, rooted: false, bombs: 0})} end)

  @impl true
  def on_signal("root", _data, ctx) do
    case Enum.filter(Context.players(ctx), & &1.alive?) do
      [] ->
        :ok

      players ->
        radiant = Enum.random(players)
        owner = ctx.owner

        Bezgelor.Events.emit(:encounter_mechanic, %{character_id: radiant.character_id, name: "Ondu Lifeweaver", mechanic: "creeping_blight", outcome: "radiant"})

        roots = for p <- players, p.guid != radiant.guid, do: {:apply_aura, p.guid, @grasp, owner}
        {roots ++ [{:apply_aura, radiant.guid, @shield, owner}, {:timer, :bomb, 2_000}], %{state(ctx) | radiant: radiant.guid, rooted: true, bombs: @bombs_per_root}}
    end
  end

  def on_signal("unroot", _data, ctx) do
    {[{:remove_aura, :players, @grasp}, {:remove_aura, :players, @shield}, {:cancel_timer, :bomb}, {:despawn, {:spawned, :bombs}}],
     %{state(ctx) | radiant: nil, rooted: false, bombs: 0}}
  end

  def on_signal("totem_down", data, ctx) do
    kind = (is_map(data) && (data[:kind] || data["kind"])) || nil
    name = @abilities[kind] || @abilities[safe_atom(kind)]
    index = name && Enum.find_value(args(ctx).abilities, &if(&1.name == name, do: &1.index))
    if index, do: [{:cancel_timer, {:ability, index}}], else: :ok
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)

  defp safe_atom(kind) when is_binary(kind), do: String.to_existing_atom(kind)
  defp safe_atom(_), do: nil

  @impl true
  def on_timer(:bomb, _data, ctx) do
    s = state(ctx)

    if s.rooted and s.bombs > 0 do
      id = if Encounter.difficulty(ctx) == "veteran", do: 70_969, else: 41_369
      level = if Encounter.difficulty(ctx) == "veteran", do: 50, else: 40

      {[{:spawn, id, @entrance, tag: :bombs, faction: 978, level: level}, {:timer, :bomb, @bomb_every_ms}], %{s | bombs: s.bombs - 1}}
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[{:despawn, {:spawned, :bombs}}], %{state(ctx) | radiant: nil, rooted: false, bombs: 0}} end)

end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.BlightBomb do
  @moduledoc """
  Ondu's Blight Bombs (41369 / 70969, Spell4 42442 "PBAE Explosion - Root Phase": 7 m,
  2.5 s channel): they walk from the entrance to Ondu and explode on the first
  player within 3 m, or when they reach him (the rooted group stands around him).
  """
  use BezgelorWorld.Script, creature: [41_369, 70_969]

  alias BezgelorWorld.Script.Context

  @explosion 42_442
  @ondu [28_721, 28_720]
  @touch 3.0
  @reach 4.0
  @speed 6.0
  @poll_ms 400

  @impl true
  def on_add_to_map(ctx) do
    base = [{:set_flags, :self, %{passive: true}}, {:auto_attack, :self, false}, {:timer, :poll, @poll_ms}]

    case ondu(ctx) do
      %{position: position} -> [{:move_to, :self, position, @speed} | base]
      nil -> base
    end
  end

  @impl true
  def on_timer(:poll, _data, ctx) do
    case Context.owner(ctx) do
      %{position: position, alive?: true} ->
        near_player = Enum.any?(Context.players_in_range(ctx, position, @touch), & &1.alive?)
        near_boss = match?(%{position: p} when p != nil, ondu(ctx)) and Context.distance(position, ondu(ctx).position) <= @reach

        if near_player or near_boss,
          do: [{:cast, :self, @explosion, :self}, {:timer, :gone, 3_000}],
          else: [{:timer, :poll, @poll_ms}]

      _ ->
        :ok
    end
  end

  def on_timer(:gone, _data, _ctx), do: [{:despawn, :self}]
  def on_timer(_name, _data, _ctx), do: :ok

  defp ondu(ctx), do: Enum.find_value(@ondu, &List.first(Context.creatures(ctx, &1)))
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.OnduTotem do
  @moduledoc """
  Ondu's veteran totems of Life (56813), Resilience (56814) and Fury (56815)
  (normal-run totems 42486, 42495, 42497 are the same): killing one stops the
  boss ability it stands for (`totem_down`).
  """
  use BezgelorWorld.Script, creature: [42_486, 42_495, 42_497, 56_813, 56_814, 56_815]

  @kinds %{42_486 => :life, 56_813 => :life, 42_495 => :shield, 56_814 => :shield, 42_497 => :fury, 56_815 => :fury}

  @impl true
  def on_add_to_map(_ctx), do: [{:set_flags, :self, %{passive: true, stationary: true}}, {:auto_attack, :self, false}]

  @impl true
  def on_death(_killer, ctx) do
    case BezgelorWorld.Script.Context.owner(ctx) do
      %{creature_id: id} ->
        kind = @kinds[id]
        for boss <- [28_721, 28_720], do: {:signal, {:creature_id, boss}, "totem_down", %{kind: kind}}

      _ ->
        :ok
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

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Shallaos do
  @moduledoc """
  Deadringer Shallaos (28600 / 28599): the encounter block plus what its timed abilities cannot say.

  ## Evidence

  One normal and three veteran runs after free-to-play (reference): normal https://youtu.be/4IhmjnZMPHM?t=80 (pull),
  veteran https://youtu.be/GraHN30eqZ8?t=64, https://youtu.be/nH_xsLjS108?t=145 and https://youtu.be/5E-aCD8zy0k?t=82
  (her cast bar can be read in this one). The client's tables name every spell "Shallaos - ..." (derived).

    * **Chimes** (`Chime`): ten, one on each of the arena's ten rounds (a community tester confirms the ten). They ring
      with Dissonant Chord when one of her attacks touches them: Impetuous Rend, Phonic Concordance, the Echo's wave and
      Reverberation each carry RavelSignal 13643 for a target that is a chime (prerequisite 16036, derived). Dissonant Chord
      carries none, so no chime sets off another (derived; the tester saw the same).
    * **The shrine** (phases `r1` to `r3`, at about 80, 55 and 25%): the chimes hum, she leaps to the stone at the arena's
      edge (Retreat 42116 to the Jump Location 40515), casts Sonic Barrier and cannot be hurt once it stands; from 9 s on
      waves of Reverberation cross the arena (`Reverberation`), and 36 s after the hum she is back
      (https://youtu.be/4IhmjnZMPHM?t=89 to 126). A stun puts the shrine off until it ends
      (https://youtu.be/5E-aCD8zy0k?t=94).
    * **Harmonic Call** (63439, veteran): the shrine's end. It stuns the group for 4.5 s (63567) and rings every chime
      (https://youtu.be/5E-aCD8zy0k?t=134 and 185).
    * **Phonic Concordance** (42011): as she comes back she leaps on the player she fights and knocks them down, strikes
      (42104), then turns to them and goes on with Impetuous Rend (https://youtu.be/4IhmjnZMPHM?t=125, 177 and 228: the same
      player three times, whom Rend hits next). On normal she comes down with her back to them, so the strike's cone
      misses (all three, no damage shown); on veteran the tester took 20,000 of it.
    * **The beacon** (veteran): Resonance is her threat list. "You currently have the most Resonance. Shallaos is hunting
      you down!" (text 375313). At the pull the tank has it with one stack, "... rings out to Shallaos with 1 Resonance!"
      (https://youtu.be/nH_xsLjS108?t=144); it goes over as soon as another has more, in the shrine phase as well (to a
      second player with 3, t=175, and back to the first with 7, t=210). On normal she has gone by threat since 2015-09-29
      (https://wildstar.fandom.com/wiki/Patch_09/29/2015).
    * **Echo** (42027): once it is cast three waves run on from her (`EchoWave`).
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorProtocol.Packets.World.ServerStoryPanelCustomShow
  alias BezgelorWorld.Script.{Context, Encounter}

  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.{
    Chime,
    EchoWave,
    Resonance,
    Reverberation
  }

  @shrine_phases ["r1", "r2", "r3"]

  @rend 42_008
  @echo 42_027
  @phonic 42_011
  @phonic_strike 42_104
  @retreat 42_116
  @barrier 42_343
  @harmonic_call 63_439
  @beacon 42_024

  @jump_location 40_515
  @wave_unit 40_434
  @echo_unit 40_825
  # Creature2 40515's place, the stone at the north of the arena (the archive's sightings of the Jump Location).
  @stone {4261.0, -800.0, -3904.0}
  @arena {4259.5, -800.0, -3860.0}
  @neutral 219

  # After the hum (read off the runs above, to about 1 s; the waves' pace and number are guesses).
  @leap_ms 50
  @barrier_ms 1_500
  @immune_ms 4_500
  @harmonic_ms 34_900
  @volleys_ms for n <- 0..5, do: 9_000 + n * 3_000

  # After she is back.
  @phonic_ms 200
  @phonic_land_ms 600
  @phonic_turn_ms 1_000
  @first_beacon_ms 1_000
  # How often she looks who has the most Resonance, and how long she keeps to them without another look.
  @beacon_ms 500
  @beacon_lasts_ms 3_600_000
  @retry_ms 250
  @reach 120.0

  @hum_text 539_125
  @chord_text 539_130
  @beacon_text 374_734
  # Her lines (LocalizedText in the order of the table; which belongs to what is a guess)
  @says %{shrine: 560_371..560_374, back: 560_375..560_379, echo: 560_380..560_384}

  @impl true
  def on_load(ctx),
    do: super(ctx) |> Encounter.chain(ctx, fn ctx -> {[], Map.put(state(ctx), :beacon, nil)} end)

  @impl true
  def on_enter_combat(target, ctx) do
    super(target, ctx)
    |> Encounter.chain(ctx, fn ctx ->
      Chime.come(ctx) ++ if(veteran?(ctx), do: [{:timer, :beacon, @first_beacon_ms}], else: [])
    end)
  end

  # A cast or a Moment of Opportunity puts the shrine off until she is free. One shrine phase does not start within another
  # (`used_up/1`).
  @impl true
  def on_damaged(attacker, amount, ctx) do
    cond do
      shrine?(ctx) -> :ok
      Encounter.busy?(ctx) -> [{:timer, :due, @retry_ms}]
      true -> super(attacker, amount, ctx)
    end
  end

  # -- the shrine ----------------------------------------------------------------------------------

  @impl true
  def on_signal("shrine", _data, ctx) do
    mechanic("shrine", "began")

    call =
      if veteran?(ctx),
        do: [{:timer, :harmonic_call, @harmonic_ms}],
        else: []

    [
      panel(@hum_text),
      say(:shrine),
      {:auto_attack, :self, false},
      {:despawn, {:spawned, :stone}},
      {:spawn, @jump_location, @stone, tag: :stone, faction: @neutral},
      {:set_flags, {:spawned, :stone},
       %{passive: true, stationary: true, invulnerable: true, untargetable: true}},
      {:timer, :leap, @leap_ms},
      {:timer, :barrier, @barrier_ms},
      {:timer, :immune, @immune_ms}
    ] ++
      call ++
      for(
        {ms, tracks} <- Enum.zip(@volleys_ms, Reverberation.volleys()),
        do: {:timer, {:volley, tracks}, ms}
      )
  end

  # The shrine is over: the encounter block has her stand for no more hurt and no more rest. She swings again once Phonic
  # Concordance is over (a community tester: "then she turns to the target and does Rend").
  def on_signal("back", _data, ctx) do
    mechanic("shrine", "over")

    {[
       {:despawn, {:spawned, :stone}},
       say(:back),
       {:timer, :phonic, @phonic_ms}
     ] ++
       if(veteran?(ctx), do: [], else: barrier_gone()), used_up(ctx)}
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_timer(:due, _data, ctx), do: on_damaged(nil, 0, ctx)

  def on_timer(:leap, _data, ctx) do
    case {shrine?(ctx), Context.spawned(ctx, :stone)} do
      {true, [stone | _]} -> [{:cast, :self, @retreat, stone}]
      _ -> :ok
    end
  end

  # (looking out over the arena)
  def on_timer(:barrier, _data, ctx),
    do: if(shrine?(ctx), do: [{:face, :self, @arena}, {:cast, :self, @barrier, :self}], else: :ok)

  def on_timer(:immune, _data, ctx),
    do: if(shrine?(ctx), do: [{:set_flags, :self, %{invulnerable: true}}], else: :ok)

  # A wave from each of the two crystals and one from her.
  def on_timer({:volley, tracks}, _data, ctx) do
    if shrine?(ctx) do
      for track <- tracks do
        {:spawn, @wave_unit, Reverberation.start(track),
         [tag: :waves, keep_height: true] ++ helper(ctx)}
      end
    else
      :ok
    end
  end

  def on_timer(:harmonic_call, _data, ctx) do
    if shrine?(ctx),
      do:
        barrier_gone() ++
          [panel(@chord_text), {:cast, :self, @harmonic_call, :self, [around: @reach]}],
      else: :ok
  end

  # -- the fight -----------------------------------------------------------------------------------

  def on_timer(:phonic, _data, ctx) do
    cond do
      state(ctx).phase in [nil | @shrine_phases] -> :ok
      Encounter.busy?(ctx) -> [{:timer, :phonic, @retry_ms}]
      true -> leap_on(foe(ctx) || Encounter.resolve_target(:nearest, ctx, @reach), ctx)
    end
  end

  # (normal: she comes down with her back to whom she leapt on)
  def on_timer({:phonic_land, away}, _data, ctx),
    do:
      if(shrine?(ctx),
        do: :ok,
        else: [{:face, :self, away}, {:cast, :self, @phonic_strike, :self}]
      )

  # The strike has gone off: she turns to whom she fights, and swings.
  def on_timer(:phonic_turn, _data, ctx) do
    if state(ctx).phase in [nil | @shrine_phases] do
      :ok
    else
      with foe when is_integer(foe) <- foe(ctx),
           %{position: position} <- Context.player(ctx, foe) do
        [{:face, :self, position}, swings()]
      else
        _ -> [swings()]
      end
    end
  end

  def on_timer(:beacon, _data, ctx) do
    again = {:timer, :beacon, @beacon_ms}

    cond do
      state(ctx).phase == nil -> :ok
      player = overtaken(ctx) -> beacon_on(player, again, ctx)
      true -> [again]
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  # Her attacks ring the chimes they touch.
  @impl true
  def on_spell_hit(spell, _hit, ctx) when spell in [@rend, @phonic_strike],
    do: Chime.struck(spell, ctx)

  def on_spell_hit(_spell, _hit, _ctx), do: :ok

  @impl true
  def on_cast_completed(@echo, hit, ctx) do
    mechanic("echo", "went_off")
    %{position: position, rotation: rotation} = Context.owner(ctx)

    waves =
      for yaw <- EchoWave.ways(elem(rotation, 0)),
          do: {:spawn, @echo_unit, position, [tag: :echoes, yaw: yaw] ++ helper(ctx)}

    [say(:echo) | Resonance.gain(hit, ctx)] ++ waves
  end

  def on_cast_completed(@harmonic_call, _hit, _ctx) do
    mechanic("harmonic_call", "detonated")
    Chime.all_ring()
  end

  def on_cast_completed(_spell, _hit, _ctx), do: :ok

  @impl true
  def on_interrupted(spells, ctx) do
    if @echo in spells, do: mechanic("echo", "interrupted")
    super(spells, ctx)
  end

  @impl true
  def on_evade(ctx), do: super(ctx) |> Encounter.chain(ctx, &over/1)

  @impl true
  def on_death(killer, ctx), do: super(killer, ctx) |> Encounter.chain(ctx, &over/1)

  # -- helpers -------------------------------------------------------------------------------------

  defp over(ctx) do
    {barrier_gone() ++
       beacon_gone(ctx) ++
       Chime.gone() ++
       [
         {:despawn, {:spawned, :waves}},
         {:despawn, {:spawned, :echoes}},
         {:despawn, {:spawned, :stone}},
         {:remove_aura, :players, Resonance.spell()}
       ], %{state(ctx) | beacon: nil}}
  end

  # (normal: the strike is the script's, cast in the moment she has turned her back)
  defp leap_on(player, ctx) when is_integer(player) do
    {opts, land} =
      if veteran?(ctx),
        do: {[], []},
        else: {[skip_proxies: [@phonic_strike]], back_to(Context.player(ctx, player), ctx)}

    [{:cast, :self, @phonic, player, opts}, {:timer, :phonic_turn, @phonic_turn_ms} | land]
  end

  defp leap_on(_nobody, _ctx), do: [swings()]

  # She comes down short of the player: the way she came from is away from them.
  defp back_to(%{position: {x, y, z}}, ctx) do
    {sx, _, sz} = Context.owner(ctx).position
    away = {sx - 100 * (x - sx), y, sz - 100 * (z - sz)}
    [{:timer, {:phonic_land, away}, @phonic_land_ms}]
  end

  defp back_to(_gone, _ctx), do: []

  defp swings, do: {:auto_attack, :self, [@rend]}

  # Her health passed these thresholds before or during the shrine phase that is over: they bring no phase of their own
  # (from 79 to 50% in one, and no hum at 55%: https://youtu.be/r2ds448xDzY?t=958 to 1001).
  defp used_up(ctx) do
    %{entered: entered} = state = state(ctx)
    pct = Context.owner(ctx).health_pct
    passed = for p <- args(ctx).phases, p.id in @shrine_phases, pct <= p.health_below, do: p.id
    %{state | entered: MapSet.union(entered, MapSet.new(passed))}
  end

  # Whom she fights: on veteran the player with the beacon, else by threat.
  defp foe(ctx), do: state(ctx).beacon || Context.tank(ctx)

  # The player she turns to now: the one with the most Resonance, when they have more than the one she hunts or that one
  # is gone; nil while she keeps to hers. With nobody ahead she takes the tank.
  defp overtaken(ctx) do
    players =
      ctx
      |> Context.players_in_range(Context.owner(ctx).position, @reach)
      |> Enum.filter(& &1.alive?)

    hunted =
      Enum.find(players, &(&1.guid == state(ctx).beacon)) ||
        Enum.find(players, &(&1.guid == Context.tank(ctx)))

    most = Enum.max_by(players, &resonance(&1, ctx), fn -> nil end)

    cond do
      most == nil -> nil
      hunted == nil or resonance(most, ctx) > resonance(hunted, ctx) -> most
      hunted.guid != state(ctx).beacon -> hunted
      true -> nil
    end
  end

  defp resonance(player, ctx), do: Context.stacks(ctx, player.guid, Resonance.spell())

  defp beacon_on(%{guid: guid} = player, again, ctx) do
    had = resonance(player, ctx)
    stack = if had == 0, do: Resonance.gain([guid], ctx), else: []

    # "$(Beacon.name) rings out to Shallaos with $c(Stacks) Resonance!"
    actors = [
      ServerStoryPanelCustomShow.player_actor(player, "Beacon"),
      ServerStoryPanelCustomShow.player_actor(player, "Stacks", max(had, 1))
    ]

    warning =
      ServerStoryPanelCustomShow.new(:urgent, @beacon_text, duration_ms: 5_000, actors: actors)

    {beacon_gone(ctx) ++
       stack ++
       [
         {:apply_aura, guid, @beacon, :self, [keep_cast: true]},
         {:fixate, :self, guid, @beacon_lasts_ms},
         {:packet, :players, warning},
         again
       ], %{state(ctx) | beacon: guid}}
  end

  defp beacon_gone(ctx) do
    case state(ctx).beacon do
      nil -> []
      guid -> [{:remove_aura, guid, @beacon}]
    end
  end

  defp barrier_gone, do: [{:stop_casting, :self}, {:remove_aura, :self, @barrier}]

  defp shrine?(ctx), do: state(ctx).phase in @shrine_phases
  defp veteran?(ctx), do: Encounter.difficulty(ctx) == "veteran"

  defp helper(ctx) do
    owner = Context.owner(ctx)
    [level: owner.level, faction: owner.faction, inherit_stats: true]
  end

  defp say(kind), do: {:say, :self, {:line, Enum.random(@says[kind])}}

  defp panel(text),
    do: {:packet, :players, ServerStoryPanelCustomShow.new(:urgent, text, duration_ms: 5_000)}

  defp mechanic(mechanic, outcome),
    do:
      Bezgelor.Events.emit(:encounter_mechanic, %{
        character_id: nil,
        name: "Deadringer Shallaos",
        mechanic: mechanic,
        outcome: outcome
      })
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Resonance do
  @moduledoc """
  Resonance (42019): 2% more damage taken for each stack (derived). Percussion, the Echo and its waves, Reverberation and
  Dissonant Chord give one with each hit (their RavelSignal 13581, derived). The map script counts them all: challenge
  2383 "The Sound and the Fury" is lost with 25.

  It is hers, whatever gave it: the row asks for a caster who fights (persistence 903, "in combat", derived), which neither
  a chime nor a wave does. It ends with its player's fight.
  """
  alias BezgelorWorld.Script.Context

  @resonance 42_019
  @shallaos [28_600, 28_599]

  @doc "The Spell4 of a stack."
  def spell, do: @resonance

  @doc "A stack for every player among `hit`."
  def gain(hit, ctx) do
    her =
      Enum.find_value(@shallaos, fn id ->
        Enum.find_value(Context.creatures(ctx, id), &(&1.alive? && &1.guid))
      end)

    for guid <- hit, her != nil, %{alive?: true} <- [Context.player(ctx, guid)] do
      [
        {:apply_aura, guid, @resonance, her, [keep_cast: true]},
        {:signal, :map, "resonance", guid}
      ]
    end
    |> Enum.concat()
  end
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Chime do
  @moduledoc """
  Shallaos' Torine Chimes (40382 / 71125): ten, each on a round of its own through her arena, in the waves too
  (https://youtu.be/nH_xsLjS108?t=174).

    * **A player who hits one** takes Percussion (42039) and a stack of Resonance, at most twice a second: Percussion
      Chime (42041) is a proc on damage taken (derived). On normal it rings as well (the second proc of 42041, to
      Dissonant Chord by way of 42099, prerequisite 14409; "player telegraph hits a chime will now trigger Dissonant
      Chord", https://wildstar.fandom.com/wiki/Patch_09/29/2015).
    * **An attack of Shallaos that touches one** rings it, on both difficulties (`struck/2`). They are on her side, so her
      spells do not take them as targets here: the script looks which stand in the attack's area.
    * **Ringing** is Dissonant Chord (42095): 2.5 s, then a circle of 8 m (derived).

  That blows do not wear them down is a guess: all ten are still there in the third shrine phase of the runs.
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorCore.Telegraph
  alias BezgelorWorld.Script.{Context, Encounter}
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Resonance

  @normal 40_382
  @veteran 71_125
  @kinds [@normal, @veteran]
  @percussion 42_039
  @percussion_ms 500
  @chord 42_095
  @chord_ms 2_500
  @faction 1306
  # Spline2, ten rounds of 16 to 20 m (derived). The pace is a guess.
  @rounds [12_097, 12_102, 12_103, 12_104, 12_105, 12_106, 12_107, 12_108, 12_109, 12_110]
  @speed 3.0
  @hit_radius 1.0

  @doc "Actions of Shallaos' script: her ten chimes come in, each on its round."
  def come(ctx) do
    {id, level} =
      if Encounter.difficulty(ctx) == "veteran", do: {@veteran, 50}, else: {@normal, 40}

    for round <- @rounds,
        [first | rest] <- [corners(round)],
        action <- on_round(id, level, round, first, rest),
        do: action
  end

  defp on_round(id, level, round, first, rest) do
    tag = {:chime, round}

    [
      {:spawn, id, first,
       tag: tag, faction: @faction, level: level, inherit_stats: true, keep_height: true},
      {:patrol, {:spawned, tag}, rest ++ [first], speed: @speed, mode: :cyclic}
    ]
  end

  # The first and the last two nodes of a round repeat its others.
  defp corners(round) do
    case BezgelorData.Store.get_spline(round) do
      {:ok, %{nodes: [_, a, b, c, d | _]}} ->
        for n <- [a, b, c, d], do: {n.position0, n.position1, n.position2}

      _ ->
        []
    end
  end

  @doc "They all go."
  def gone, do: for(id <- @kinds, do: {:despawn, {:creature_id, id}})

  @doc "They all ring (Harmonic Call)."
  def all_ring, do: for(id <- @kinds, do: {:signal, {:creature_id, id}, "ring", nil})

  @doc "Actions of an attacker's script: the chimes in the area of its `spell` ring."
  def struck(spell, ctx) do
    %{position: position, rotation: rotation} = Context.owner(ctx)

    areas =
      for td <- BezgelorData.Store.get_spell4_telegraphs(spell),
          do:
            Telegraph.new(td, position, elem(rotation, 0),
              caster_hit_radius: @hit_radius,
              caster_is_player: false
            )

    for id <- @kinds,
        %{alive?: true} = chime <- Context.creatures(ctx, id),
        Enum.any?(areas, &Telegraph.inside?(&1, chime.position, @hit_radius)),
        do: {:signal, {:creature, chime.guid}, "ring", nil}
  end

  @impl true
  def on_load(ctx),
    do:
      super(ctx)
      |> Encounter.chain(ctx, fn ctx ->
        {[], Map.merge(state(ctx), %{rung_until: nil, hit_at: nil})}
      end)

  @impl true
  def on_add_to_map(_ctx),
    do: [
      {:set_flags, :self,
       %{passive: true, never_fights: true, no_loot: true, no_experience: true}}
    ]

  @impl true
  def on_damaged(attacker, amount, ctx) do
    now = Context.now(ctx)
    %{hit_at: hit_at} = s = state(ctx)

    if amount > 0 and Context.player(ctx, attacker) != nil and
         (hit_at == nil or now - hit_at >= @percussion_ms) do
      strike = [
        {:set_health, :self, {:pct, 100}},
        {:cast, :self, @percussion, attacker} | Resonance.gain([attacker], ctx)
      ]

      {strike, %{s | hit_at: now}}
      |> Encounter.chain(ctx, &if(Encounter.difficulty(ctx) == "normal", do: ring(&1), else: :ok))
    else
      [{:set_health, :self, {:pct, 100}}]
    end
  end

  @impl true
  def on_signal("ring", _data, ctx), do: ring(ctx)
  def on_signal(name, data, ctx), do: super(name, data, ctx)

  # (one that rings already does not start again)
  defp ring(ctx) do
    s = state(ctx)
    now = Context.now(ctx)

    if s.rung_until == nil or now >= s.rung_until,
      do: {[{:cast, :self, @chord, :self}], %{s | rung_until: now + @chord_ms}},
      else: :ok
  end

  @impl true
  def on_spell_hit(@chord, hit, ctx), do: Resonance.gain(hit, ctx)
  def on_spell_hit(_spell, _hit, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Reverberation do
  @moduledoc """
  A wave of the shrine phase: the unit "Reverberation" (40434) carries 42042, an arc 24 m wide and 8 m deep that strikes four
  times a second, across the arena (all derived).

    * **The ways** are splines of the map (derived): six from the crystal in the south-east (12119 to 12124), six from the one
      in the south-west (12125 to 12130), and one to each side of her stone (20327, 20329). They begin at the two great
      crystals (`PRP_Relic_Statue_Torine_001`) and at her, and a community tester saw the waves come from there.
    * **The rhythm**: every 3 s (the tester), from 9 s after the hum until the arena is clear at 31 to 35 s
      (https://youtu.be/GraHN30eqZ8?t=84).
    * **No place is spared**: six volleys and six ways from each crystal, so each way comes once a phase. A patch took a safe
      place out of the arena (2015-02-03, "an unintended safe zone during Reverberation"), and with fewer ways some would be.
    * Guesses: the pace (8 m/s, so that the last is over as she comes back) and the order of the ways (by lot).
  """
  use BezgelorWorld.Script, creature: [40_434]

  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.{Chime, Resonance}

  @wave 42_042
  @strike 42_043
  @speed 8.0
  @from_east Enum.to_list(12_119..12_124)
  @from_west Enum.to_list(12_125..12_130)
  @from_her [20_327, 20_329]

  @doc "The ways of a shrine phase's six volleys, by lot: each of a crystal's six once, her two in turn."
  def volleys,
    do:
      Enum.zip_with(
        [
          Enum.shuffle(@from_east),
          Enum.shuffle(@from_west),
          Enum.take(Stream.cycle(@from_her), 6)
        ],
        & &1
      )

  @doc "All ways."
  def tracks, do: @from_east ++ @from_west ++ @from_her

  @doc "Where a way begins."
  def start(track), do: track |> way() |> elem(0)

  # (the first and the last node are control points)
  @doc "Where a way begins and ends."
  def way(track) do
    {:ok, %{nodes: nodes}} = BezgelorData.Store.get_spline(track)
    {place(Enum.at(nodes, 1)), place(Enum.at(nodes, -2))}
  end

  defp place(n), do: {n.position0, n.position1, n.position2}

  @doc "Metres a second."
  def speed, do: @speed

  @impl true
  def on_load(ctx) do
    %{position: position} = Context.owner(ctx)

    {from, to} =
      tracks()
      |> Enum.map(&way/1)
      |> Enum.min_by(fn {from, _} -> Context.distance(from, position) end)

    [
      {:set_flags, :self, %{invulnerable: true, passive: true, untargetable: true}},
      {:auto_attack, :self, false},
      {:face, :self, to},
      {:cast, :self, @wave, :self, [turning: true, flat: true]},
      {:move_to, :self, to, @speed},
      {:timer, :over, round(Context.distance(from, to) / @speed * 1000) + 200}
    ]
  end

  @impl true
  def on_spell_hit(@strike, hit, ctx), do: Resonance.gain(hit, ctx) ++ Chime.struck(@strike, ctx)
  def on_spell_hit(_spell, _hit, _ctx), do: :ok

  @impl true
  def on_timer(:over, _data, _ctx), do: [{:despawn, :self}]
  def on_timer(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.EchoWave do
  @moduledoc """
  A wave of Shallaos' Echo: the unit "Echo" (40825) carries 42262, an arc 5 m deep that strikes four times a second, away from
  her, one along each of the three cones of the cast (20 degrees apart, all derived). How far and how fast is a guess: every
  run after free-to-play interrupts the Echo.
  """
  use BezgelorWorld.Script, creature: [40_825]

  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.{Chime, Resonance}

  @wave 42_262
  @strike 42_263
  @speed 10.0
  @length 30.0
  @apart :math.pi() / 9

  @doc "The facings of the three waves of an Echo cast along `yaw`."
  def ways(yaw), do: [yaw - @apart, yaw, yaw + @apart]

  @impl true
  def on_load(ctx) do
    %{position: {x, y, z}, rotation: rotation} = Context.owner(ctx)
    yaw = elem(rotation, 0)
    to = {x - :math.sin(yaw) * @length, y, z - :math.cos(yaw) * @length}

    [
      {:set_flags, :self, %{invulnerable: true, passive: true, untargetable: true}},
      {:auto_attack, :self, false},
      {:cast, :self, @wave, :self, [turning: true, flat: true]},
      {:move_to, :self, to, @speed},
      {:timer, :over, round(@length / @speed * 1000)}
    ]
  end

  @impl true
  def on_spell_hit(@strike, hit, ctx), do: Resonance.gain(hit, ctx) ++ Chime.struck(@strike, ctx)
  def on_spell_hit(_spell, _hit, _ctx), do: :ok

  @impl true
  def on_timer(:over, _data, _ctx), do: [{:despawn, :self}]
  def on_timer(_name, _data, _ctx), do: :ok
end

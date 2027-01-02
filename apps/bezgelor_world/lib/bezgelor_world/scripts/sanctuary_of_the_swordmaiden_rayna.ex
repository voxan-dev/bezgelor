defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Rayna do
  @moduledoc """
  Rayna Darkspeaker (28733 / 28732): the encounter block plus what its timed abilities cannot say.

  ## Evidence

  Five veteran runs after free-to-play, second by second (reference): https://youtu.be/nH_xsLjS108?t=574 (pull),
  https://youtu.be/GraHN30eqZ8?t=899, https://youtu.be/QKUUOZbeyQ0?t=329, and two long ones that show what repeats,
  https://youtu.be/pr6-p_lVSws?t=7 and https://youtu.be/hDjkV07tGBU?t=31; one on Prime
  (https://youtu.be/r2ds448xDzY?t=1271); on normal, where there is none after it, one of June 2014
  (https://youtu.be/C1xT_STOemE?t=5). The client's tables name every spell "e486 - Rayna - ..." and time what a cast
  does (SpellPhase, derived).

    * **A round** (phases `1` and `p2`): a Flame Leash every 20 s, and while it holds its player Raging Lava at them every
      2 s, 5 times at most (https://youtu.be/r2ds448xDzY?t=1278, https://youtu.be/nH_xsLjS108?t=583). The leash destroyed,
      the lava ends (https://youtu.be/hDjkV07tGBU?t=39: two casts, the fire out at 44; https://youtu.be/pr6-p_lVSws?t=22).
      That it ends for a player who frees themselves too is a guess: at https://youtu.be/GraHN30eqZ8?t=908 and 955 the
      leash burns on and no lava comes.
    * **Smoldering** has its own clock, every 14 s (https://youtu.be/pr6-p_lVSws?t=28 and 43); what falls due amid the
      lava comes right after it (https://youtu.be/pr6-p_lVSws?t=100 and 120).
    * **The round first**: a wave that is due waits until the round is over. On Prime her health passed 70% at
      https://youtu.be/r2ds448xDzY?t=1281, amid the lava, and the wave came at 1288, 11 s after the leash; in the
      veteran runs no wave comes sooner than 8 s after one.
    * **Flame Leash**: a unit of its own (40458, named by the Tether's CCStateAdditionalData 98, 10 m) burns where
      the player stood; destroying it frees them (`FlameLeash`).
    * **Smoldering**: a debuff on one player on normal (42322, 4 s), on three on veteran (63319, 5 s); where they stand
      as it ends a Lava Pool (40943) stays (`LavaPool`). A geyser takes the debuff off without a pool (16257).
    * **Molten Wave** (42184, 42236; 32 s): the client's phases of the cast are the fight's: Fire Shield and the geysers
      at 0 s, then a RavelSignal 13702 every 4 s from 5 s to 25 s. Each signal is one wall (`MoltenWave`); the script
      times them itself, since a creature's signals to itself do not reach its scripts. The burndown's casts (42295
      normal, 63350 veteran) send one signal, on veteran one of four: a side of the room each.
      The geysers (42125) take 12.5% of a player's health twice a second for 5 s as long as a quarter is left (22677), and
      little after that.
    * **The columns of fire round her before the pull** (54633, on the "Task Node" units 37590 of target group 7853) and
      the lava she throws at them (54634): https://youtu.be/nH_xsLjS108?t=560 and
      https://youtu.be/QKUUOZbeyQ0?t=318. They are out 3 s after the pull. How many and where they stand is a guess.
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorProtocol.Packets.World.ServerStoryPanelCustomShow
  alias BezgelorWorld.Script.{Context, Encounter}

  @rounds ["1", "p2"]
  @burndown "burn"

  @leash_spell 42_087
  @leash_unit 40_458
  @leash_text 375_732
  @lava 42_059
  @lava_first_ms 1_500
  @lava_every_ms 2_000
  @lava_casts 5
  # The round is over as the leash burns out.
  @lava_round_ms 11_000
  @pool 40_943
  @mover 40_769
  @smoldering %{0 => {42_322, 1, 4_000}, 1 => {63_319, 3, 5_000}}
  @rumble_text 375_174

  # What the phases of her casts set off (SpellPhase, derived): in a wave the ground rumbles and the first wall comes at
  # 5 s, five more follow 4 s apart; in the burndown one wall comes as the cast ends (42295 on normal, 63350 on veteran).
  @rumble_ms 5_000
  @walls_ms for n <- 0..5, do: @rumble_ms + n * 4_000
  @burndown_wall_ms %{"normal" => 1_500, "veteran" => 1_000}

  # Her lines (LocalizedText in the order of the table, heard in the runs above, in chat at https://youtu.be/pr6-p_lVSws?t=66)
  @says %{
    leash: 560_302..560_306,
    smoldering: 560_307..560_311,
    wave_start: 560_323..560_327,
    wave_end: 560_328..560_332,
    burndown: 560_333..560_337
  }

  @column 37_590
  @column_spell 54_633
  @column_ms 35_000
  @flavor_lava 54_634
  @flavor_ms 5_000
  @columns 6
  @columns_radius 13.0

  @impl true
  def on_load(ctx) do
    super(ctx) |> Encounter.chain(ctx, fn _ -> flavor(ctx) end)
  end

  @impl true
  def on_enter_combat(target, ctx) do
    super(target, ctx)
    |> Encounter.chain(ctx, fn _ ->
      [{:cancel_timer, :flavor}, {:despawn, {:spawned, :columns}}]
    end)
  end

  @impl true
  def on_signal("leash", _data, ctx) do
    case pick(ctx, 1) do
      [%{guid: guid, position: position}] ->
        owner = Context.owner(ctx)

        {[
           {:despawn, {:spawned, :leash}},
           {:spawn, @leash_unit, position,
            tag: :leash, level: owner.level, faction: owner.faction, inherit_stats: true},
           {:timer, :tie, 50, guid},
           panel(@leash_text),
           say(:leash)
         ] ++ lava(guid),
         Map.put(state(ctx), :in_round, true)}

      [] ->
        :ok
    end
  end

  # (due amid the lava, it waits for the round's end)
  def on_signal("smoldering", _data, ctx) do
    s = state(ctx)
    if Map.get(s, :in_round, false), do: {[], Map.put(s, :smoldering_due, true)}, else: smolder(ctx)
  end

  # A Molten Wave's cast has begun. Its walls all come from one side: both waves send the same signal (13702).
  def on_signal("wave", _data, _ctx) do
    Bezgelor.Events.emit(:encounter_mechanic, %{
      character_id: nil,
      name: "Rayna Darkspeaker",
      mechanic: "molten_wave",
      outcome: "geysers"
    })

    [
      # (no `cast_range`: standing still and not to be hurt, she would give up whom she cannot see for 10 s, and go home)
      {:set_flags, :self, %{cast_range: nil}},
      say(:wave_start),
      {:timer, :rumble, @rumble_ms}
      | for({ms, n} <- Enum.with_index(@walls_ms), do: {:timer, {:wall, n}, ms, 0})
    ]
  end

  def on_signal("wave_over", _data, _ctx), do: [say(:wave_end)]

  # The burndown's: from the one side on normal, from any of the four on veteran (63350 draws one of four signals).
  def on_signal("burndown_wave", _data, ctx) do
    difficulty = Encounter.difficulty(ctx)
    side = if difficulty == "veteran", do: Enum.random(0..3), else: 0

    [
      say(:burndown),
      panel(@rumble_text),
      {:timer, {:wall, :burndown}, @burndown_wall_ms[difficulty], side}
    ]
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)

  # In a round no wave begins, however far her health falls; the first wave comes before the second.
  @impl true
  def on_damaged(attacker, amount, ctx) do
    s = state(ctx)

    cond do
      Map.get(s, :in_round, false) -> :ok
      s.phase == "1" and wave_due(ctx) -> [{:timer, {:enter_phase, "m1"}, 0}]
      true -> super(attacker, amount, ctx)
    end
  end

  @impl true
  def on_timer(:tie, player, ctx) do
    with [unit | _] <- Context.spawned(ctx, :leash),
         %{alive?: true} <- Context.player(ctx, player) do
      [{:apply_aura, player, @leash_spell, :self, [origin: unit, keep_cast: true]}]
    else
      _ -> :ok
    end
  end

  # (a leash destroyed, or its player free of it: no one to throw at any more, the round is over)
  def on_timer({:leash_lava, _n}, player, ctx) do
    with true <- state(ctx).phase in @rounds,
         true <- Enum.any?(Context.spawned(ctx, :leash), &match?(%{alive?: true}, Context.creature(ctx, &1))),
         %{alive?: true} <- Context.player(ctx, player),
         true <- Context.has_aura?(ctx, player, @leash_spell) do
      [{:cast, :self, @lava, player}]
    else
      _ -> round_over(ctx)
    end
  end

  def on_timer(:round_over, _data, ctx), do: round_over(ctx)

  def on_timer(:rumble, _data, _ctx), do: [panel(@rumble_text)]
  def on_timer({:wall, _n}, side, ctx), do: wall(side, ctx)

  # The debuff has run out: a pool where its player stands, unless a wave has begun (its geysers took the debuff).
  def on_timer({:pool, player}, _data, ctx) do
    owner = Context.owner(ctx)

    with true <- state(ctx).phase in [@burndown | @rounds],
         %{alive?: true, position: position} <- Context.player(ctx, player) do
      [
        {:spawn, @pool, position,
         tag: :pools, level: owner.level, faction: owner.faction, inherit_stats: true}
      ]
    else
      _ -> :ok
    end
  end

  def on_timer(:flavor, passed, ctx) do
    case {state(ctx).phase, Context.spawned(ctx, :columns)} do
      {nil, [_ | _] = columns} ->
        passed = passed + @flavor_ms
        again? = passed >= @column_ms
        burn = if again?, do: for(c <- columns, do: {:cast, c, @column_spell, c}), else: []

        [
          {:cast, :self, @flavor_lava, Enum.random(columns)},
          {:timer, :flavor, @flavor_ms, if(again?, do: 0, else: passed)} | burn
        ]

      _ ->
        :ok
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_evade(ctx), do: super(ctx) |> Encounter.chain(ctx, fn _ -> gone() end)

  @impl true
  def on_reset(ctx), do: super(ctx) |> Encounter.chain(ctx, fn _ -> flavor(ctx) end)

  @impl true
  def on_death(killer, ctx), do: super(killer, ctx) |> Encounter.chain(ctx, fn _ -> gone() end)

  # (a wall on its way runs on: https://youtu.be/nH_xsLjS108?t=714, three seconds after her death)
  defp gone,
    do: [
      {:despawn, {:spawned, :pools}},
      {:despawn, {:spawned, :leash}},
      {:remove_aura, :players, @leash_spell}
    ]

  defp lava(player) do
    for(
      n <- 0..(@lava_casts - 1),
      do: {:timer, {:leash_lava, n}, @lava_first_ms + n * @lava_every_ms, player}
    ) ++ [{:timer, :round_over, @lava_round_ms}]
  end

  # The wave her health has called for meanwhile begins now, or else the Smoldering that has fallen due.
  defp round_over(ctx) do
    s = state(ctx)
    in_round? = Map.get(s, :in_round, false)
    due = if in_round?, do: wave_due(ctx)

    next =
      cond do
        due -> [{:timer, {:enter_phase, due}, 0}]
        in_round? and Map.get(s, :smoldering_due, false) and s.phase in @rounds -> smolder(ctx)
        true -> []
      end

    {[{:cancel_timer, :round_over} | for(n <- 0..(@lava_casts - 1), do: {:cancel_timer, {:leash_lava, n}})] ++
       next, Map.merge(s, %{in_round: false, smoldering_due: false})}
  end

  # The next wave, if her health has reached its threshold.
  defp wave_due(ctx) do
    next = %{"1" => "m1", "p2" => "m2"}[state(ctx).phase]

    with %{health_below: below} <- Enum.find(args(ctx).phases, &(&1.id == next)),
         %{alive?: true, health_pct: pct} when pct <= below <- Context.owner(ctx) do
      next
    else
      _ -> nil
    end
  end

  defp smoldering(ctx),
    do: @smoldering[if(Encounter.difficulty(ctx) == "veteran", do: 1, else: 0)]

  defp wall(side, ctx) do
    owner = Context.owner(ctx)
    {from, _to} = BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.MoltenWave.way(side)

    Bezgelor.Events.emit(:encounter_mechanic, %{
      character_id: nil,
      name: "Rayna Darkspeaker",
      mechanic: "molten_wave",
      outcome: "wall"
    })

    [
      {:spawn, @mover, from,
       tag: :walls,
       level: owner.level,
       faction: owner.faction,
       inherit_stats: true,
       keep_height: true}
    ]
  end

  defp smolder(ctx) do
    {spell, count, ms} = smoldering(ctx)

    case pick(ctx, count) do
      [] ->
        []

      players ->
        [
          say(:smoldering)
          | Enum.flat_map(
              players,
              &[{:cast, :self, spell, &1.guid}, {:timer, {:pool, &1.guid}, ms}]
            )
        ]
    end
  end

  defp pick(ctx, count) do
    ctx
    |> Context.players_in_range(Context.owner(ctx).position, 60.0)
    |> Enum.filter(& &1.alive?)
    |> Enum.take_random(count)
  end

  defp flavor(ctx) do
    case Context.owner(ctx) do
      %{position: {x, y, z}} ->
        columns =
          for n <- 0..(@columns - 1) do
            angle = 2 * :math.pi() * n / @columns

            {:spawn, @column,
             {x + @columns_radius * :math.cos(angle), y, z + @columns_radius * :math.sin(angle)},
             tag: :columns, faction: 219}
          end

        [{:despawn, {:spawned, :columns}} | columns] ++
          [{:cast, {:spawned, :columns}, @column_spell, :self}, {:timer, :flavor, @flavor_ms, 0}]

      _ ->
        []
    end
  end

  defp say(kind), do: {:say, :self, {:line, Enum.random(@says[kind])}}

  defp panel(text),
    do: {:packet, :players, ServerStoryPanelCustomShow.new(:urgent, text, duration_ms: 5_000)}
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.FlameLeash do
  @moduledoc """
  Rayna's Flame Leash (40458, "Flame Leash - Tether Unit"): it burns everyone within 5 m (42091: from 1 s on, twice a
  second for 10 s, derived) and holds its player 10 m from it. Destroyed, it lets them go; after 10 s it is burned out.
  """
  use BezgelorWorld.Script, creature: [40_458]

  @burn 42_091
  @tether 42_087
  @lasts_ms 11_000

  @impl true
  def on_load(_ctx),
    do: [
      {:set_flags, :self,
       %{passive: true, stationary: true, fixed_facing: true, no_experience: true, no_loot: true}},
      {:auto_attack, :self, false},
      {:cast, :self, @burn, :self},
      {:timer, :out, @lasts_ms}
    ]

  @impl true
  def on_timer(:out, _data, _ctx), do: [{:despawn, :self}]
  def on_timer(_name, _data, _ctx), do: :ok

  @impl true
  def on_death(_killer, _ctx), do: [{:remove_aura, :players, @tether}, {:clear_corpse, :self}]
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.LavaPool do
  @moduledoc """
  Smoldering's Lava Pool (40943): 42323, a circle of 5 m that burns twice a second and has no end of its own (derived).
  A wall of Molten Wave that passes takes it away (`MoltenWave`), and so does the fight's end.
  """
  use BezgelorWorld.Script, creature: [40_943]

  @impl true
  def on_load(_ctx),
    do: [
      {:set_flags, :self,
       %{passive: true, stationary: true, invulnerable: true, untargetable: true}},
      {:auto_attack, :self, false},
      {:cast, :self, 42_323, :self}
    ]
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.MoltenWave do
  @moduledoc """
  A wall of Rayna's Molten Wave: the unit "Molten Wave - Mover" (40769), which crosses the room and burns whoever it
  passes over but for one gap.

    * **The way**: the client's splines 16622 (east to west) and 19299 (north to south), one straight line each
      (derived); Jabbithole's sightings of a second "Rayna Darkspeaker" lie on both. The waves run 16622 from its start,
      the back of the room; the burndown on veteran comes from the four ends. Which end belongs to which of the other
      three signals is a guess.
    * **The pace**: 9 m/s, from the middle of the room 5.3 s and its end 9.7 s after the signal
      (https://youtu.be/nH_xsLjS108?t=677, 682 and 686; to about 1 m/s).
    * **The gap**: 54397 draws one of five walls (54394, 54401 to 54404), each with its gap 15 m further along; 80442 to
      80446 are the green strips that mark them (all derived; https://youtu.be/GraHN30eqZ8?t=926).
    * **Pools**: the walls' DespawnUnit row takes Lava Pools (prerequisite 19142: creature 40943); the area here takes
      only foes, so the script does it, sparing one in the gap.
  """
  use BezgelorWorld.Script, creature: [40_769]

  alias BezgelorWorld.Script.Context

  @east {5085.87, -757.48, -3320.0}
  @west {4992.22, -757.7, -3320.0}
  @north {5042.0, -757.55, -3377.5}
  @south {5042.0, -758.09, -3262.75}
  @ways {{@east, @west}, {@west, @east}, {@north, @south}, {@south, @north}}
  @speed 9.0

  # {wall, green strip, the gap's offset (m, to the wall's own x)}
  @walls [
    {54_394, 80_442, -30.0},
    {54_401, 80_443, -15.0},
    {54_402, 80_444, 0.0},
    {54_403, 80_445, 15.0},
    {54_404, 80_446, 30.0}
  ]
  @half_gap 7.0
  # (the areas are centred on the unit, 6 m deep)
  @half_depth 3.0
  @pool 40_943
  @look_ms 200

  @doc "Where the wall of a side (0 to 3) starts and ends."
  def way(side), do: elem(@ways, side)

  @doc "The walls: `{spell, green strip, offset of the gap}`."
  def walls, do: @walls

  @doc "Metres a second."
  def speed, do: @speed

  @impl true
  def on_load(ctx) do
    %{position: position} = Context.owner(ctx)

    {from, to} =
      @ways
      |> Tuple.to_list()
      |> Enum.min_by(fn {from, _} -> Context.distance(from, position) end)

    {wall, strip, gap} = Enum.random(@walls)
    ms = round(Context.distance(from, to) / @speed * 1000)

    {[
       {:set_flags, :self, %{invulnerable: true, passive: true, untargetable: true}},
       {:auto_attack, :self, false},
       {:face, :self, to},
       {:cast, :self, strip, :self, [turning: true, draw_telegraphs: false]},
       {:cast, :self, wall, :self, [turning: true, draw_telegraphs: false]},
       {:move_to, :self, to, @speed},
       {:timer, :pools, @look_ms},
       {:timer, :over, ms + 200}
     ], %{from: from, to: to, gap: gap}}
  end

  @impl true
  def on_timer(:over, _data, _ctx), do: [{:despawn, :self}]

  def on_timer(:pools, _data, ctx) do
    s = state(ctx)
    at = Context.owner(ctx).position

    for(p <- Context.creatures(ctx, @pool), burned?(p.position, at, s), do: {:despawn, p.guid}) ++
      [{:timer, :pools, @look_ms}]
  end

  def on_timer(_name, _data, _ctx), do: :ok

  defp burned?({px, _, pz}, {x, _, z}, %{from: {fx, _, fz}, to: {tx, _, tz}, gap: gap}) do
    length = :math.sqrt((tx - fx) ** 2 + (tz - fz) ** 2)
    {dx, dz} = {(tx - fx) / length, (tz - fz) / length}
    ahead = (px - x) * dx + (pz - z) * dz
    aside = side({px - x, pz - z}, {dx, dz})
    abs(ahead) <= @half_depth and abs(aside - gap) > @half_gap
  end

  # How far to its own +x a point lies for one that looks along {dx, dz} (as `BezgelorCore.Telegraph` turns an offset).
  defp side({x, z}, {dx, dz}), do: x * dz - z * dx
end

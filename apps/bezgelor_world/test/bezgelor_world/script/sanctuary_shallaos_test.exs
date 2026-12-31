defmodule BezgelorWorld.Script.SanctuaryShallaosTest.Spawner do
  @moduledoc false
  use BezgelorWorld.Script

  @impl true
  def on_signal(:spawn, {creature_id, position, level, opts}, ctx),
    do: [
      {:spawn, creature_id, position, [tag: :spawned, level: level, faction: 1306] ++ opts},
      # (as her helpers have it from her: `helpers_inherit`)
      {:set_flags, {:spawned, :spawned},
       %{difficulty: BezgelorWorld.Script.Context.instance(ctx).difficulty}}
    ]

  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Script.SanctuaryShallaosTest do
  @moduledoc """
  Deadringer Shallaos (28600 / 28599, Sanctuary of the Swordmaiden) in a real zone, her scripts bound as the server binds
  them (`Script.Registry`): the ten chimes and what rings them, the shrine with its barrier and its rolling waves, Phonic
  Concordance, Harmonic Call, the beacon and the Echo. The damage is measured on players' health.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Script.SanctuaryShallaosTest.Spawner
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden, as: Dungeon
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.{EchoWave, Reverberation}
  alias BezgelorWorld.Test.SpellPacketDecode

  @normal 28_600
  @veteran 28_599
  @wave 40_434
  @echo_wave 40_825
  @resonance 42_019
  @chord 42_095
  # Her place in the dungeon (WorldLocation2 22123) and the stone of the shrine.
  @at {4259.54, -799.45, -3886.19}
  @stone {4261.0, -800.0, -3904.0}
  @health 200_000

  # -- helpers -------------------------------------------------------------------------------------

  defp chime_id(@normal), do: 40_382
  defp chime_id(@veteran), do: 71_125

  defp spec_for(creature_id) do
    [{_module, spec}] = Registry.lookup(:creature, creature_id)
    spec
  end

  defp zone(boss, change) do
    scripts =
      for id <- [boss, chime_id(boss), @wave, @echo_wave],
          {module, spec} <- Registry.lookup(:creature, id) do
        {:creature, [id], module, if(id == boss, do: change.(spec), else: spec)}
      end

    start_zone(
      scripts: [{:map, :all, Spawner, nil}, {:map, :all, Dungeon, nil} | scripts],
      instance: %{
        kind: :dungeon,
        owner: nil,
        difficulty: if(boss == @veteran, do: 1, else: 0),
        defeated: []
      }
    )
  end

  defp join(zone, id, {dx, dz}, health \\ @health) do
    {x, y, z} = @at

    guid =
      enter(zone, connection(),
        id: id,
        position: {x + dx, y, z + dz},
        luck: false,
        character: %{level: 50}
      )

    :ok =
      Instance.update_entity(
        zone,
        guid,
        &(%{&1 | health: health, max_health: health}
          |> Map.put(:properties, %{33 => 0.0, 101 => 0.0}))
      )

    guid
  end

  defp spawn_unit(zone, creature_id, at, opts \\ []) do
    Instance.scripts(zone, {:signal_maps, :spawn, {creature_id, at, 50, opts}})

    guid =
      eventually(
        fn ->
          with [c | _] <- creatures_of(zone, creature_id, at, 4.0),
               do: c.entity.guid,
               else: (_ -> nil)
        end,
        3_000
      )

    assert guid, "#{creature_id} did not spawn: #{inspect(script_errors(zone), limit: 3)}"
    guid
  end

  defp health(zone, player) do
    {:ok, e} = Instance.get_entity(zone, player)
    e.health
  end

  defp place(zone, guid), do: Instance.get_creature(zone, guid).entity.position

  defp units(zone, id),
    do: zone |> creatures_of(id, @at, 200.0) |> Enum.filter(&(&1.entity.health > 0))

  defp casts(zone),
    do: for({_, action} <- actions(zone), elem(action, 0) == :cast, do: elem(action, 2))

  defp phase(zone), do: script_state(zone, "Deadringer Shallaos").phase
  defp stacks(zone), do: script_state(zone, "SanctuaryOfTheSwordmaiden").resonance
  defp flat({x, _, z}, {a, _, b}), do: :math.sqrt((x - a) ** 2 + (z - b) ** 2)

  defp to_pct(zone, boss, player, pct) do
    c = Instance.get_creature(zone, boss)
    damage(zone, boss, player, c.entity.health - trunc(c.entity.max_health * pct / 100))
  end

  # Her fight with only the abilities named; no swings unless `swings`.
  defp only(spec, names, swings \\ false) do
    abilities =
      for {a, i} <- spec.abilities |> Enum.filter(&(&1.name in names)) |> Enum.with_index(),
          do: %{a | index: i}

    %{spec | abilities: abilities, auto_attack: swings && spec.auto_attack}
  end

  defp early_echo(spec),
    do:
      spec
      |> only(["Echo"])
      |> Map.update!(:abilities, fn [e] -> [%{e | first_ms: 200, jitter_ms: 0}] end)

  # A fight begun by the first of the players, each at an offset (x, z) from her.
  defp pulled(boss, change, offsets) do
    zone = zone(boss, change)
    players = for {offset, id} <- Enum.with_index(offsets, 1), do: join(zone, id, offset)
    guid = spawn_unit(zone, boss, @at)
    {:ok, :damaged, _} = damage(zone, guid, hd(players), 1)
    assert eventually(fn -> length(units(zone, chime_id(boss))) == 10 end, 3_000), "ten chimes"
    {zone, guid, players}
  end

  defp ringing(zone, chime),
    do: chime in for({_, {:signal, {:creature, guid}, "ring", _}} <- actions(zone), do: guid)

  defp chords(zone), do: Enum.count(casts(zone), &(&1 == @chord))

  defp cc_states(zone, unit),
    do: for(a <- Instance.spell_state(zone, unit).auras, cc = Map.get(a, :cc_state), do: cc)

  # The least health a player has had in `ms`.
  defp least(zone, player, ms) do
    stop = System.monotonic_time(:millisecond) + ms

    fn -> Process.sleep(50) && health(zone, player) end
    |> Stream.repeatedly()
    |> Stream.take_while(fn _ -> System.monotonic_time(:millisecond) < stop end)
    |> Enum.min()
  end

  # -- the data ------------------------------------------------------------------------------------

  test "both difficulties: shrines at 80, 55 and 25% that last 36 s, the Echo 10 s after the pull and 9 s after each" do
    for id <- [@normal, @veteran] do
      spec = spec_for(id)
      assert for(p <- spec.phases, p.id in ~w(r1 r2 r3), do: p.health_below) == [80, 55, 25]

      for p <- spec.phases, p.id in ~w(r1 r2 r3) do
        assert Enum.any?(p.on_enter, &match?({:timer, {:enter_phase, _}, 36_000}, &1))
      end

      assert [%{spell4_id: 42_027, first_ms: 10_000, resume_ms: 9_000}] = spec.abilities
      assert spec.interrupt_armor == if(id == @normal, do: 2, else: 3)
    end
  end

  # -- the chimes ----------------------------------------------------------------------------------

  test "each of the ten chimes goes a round of its own" do
    {zone, _boss, _} = pulled(@normal, &only(&1, []), [{0.0, 4.0}])
    chimes = for c <- units(zone, 40_382), do: c.entity.guid
    before = Map.new(chimes, &{&1, place(zone, &1)})
    Process.sleep(2_000)

    rounds =
      for chime <- chimes do
        at = {x, _, z} = place(zone, chime)
        # (3 m/s for 2 s, less as the crow flies where its round bends)
        assert_in_delta flat(at, before[chime]), 5.0, 3.5

        round =
          Enum.find([12_097 | Enum.to_list(12_102..12_110)], fn id ->
            {:ok, %{nodes: [_, a, _, c | _]}} = BezgelorData.Store.get_spline(id)
            {x0, x1} = Enum.min_max([a.position0, c.position0])
            {z0, z1} = Enum.min_max([a.position2, c.position2])
            x > x0 - 0.5 and x < x1 + 0.5 and z > z0 - 0.5 and z < z1 + 0.5
          end)

        assert round, "chime at #{inspect(at)} is on no round"
        round
      end

    assert length(Enum.uniq(rounds)) == 10
  end

  test "normal: who hits a chime takes Percussion and Resonance, and it rings: 8 m, no farther, and no other chime with it" do
    # (the chimes hang beside the arena, away from the rounds of the ten)
    {zone, _boss, [near, far]} = pulled(@normal, &only(&1, []), [{65.0, -40.0}, {46.0, -40.0}])
    {x, y, z} = @at
    chime = spawn_unit(zone, 40_382, {x + 60.0, y, z - 40.0})
    other = spawn_unit(zone, 40_382, {x + 61.0, y, z - 35.0})

    {:ok, :damaged, _} = damage(zone, chime, near, 500)
    assert least(zone, near, 500) < @health, "Percussion"
    assert eventually(fn -> stacks(zone) == 1 end, 1_000)
    assert eventually(fn -> chords(zone) == 1 end, 1_000)

    struck = health(zone, near)
    assert least(zone, near, 3_000) < struck, "Dissonant Chord"
    assert health(zone, far) == @health
    assert stacks(zone) == 2
    assert chords(zone) == 1
    refute ringing(zone, other)

    c = Instance.get_creature(zone, chime)
    assert c.entity.health == c.entity.max_health
    assert script_errors(zone) == []
  end

  test "veteran: who hits a chime takes Percussion and Resonance, but it does not ring" do
    {zone, _boss, [player, _]} = pulled(@veteran, &only(&1, []), [{65.0, -40.0}, {-3.0, 4.0}])
    {x, y, z} = @at
    chime = spawn_unit(zone, 71_125, {x + 60.0, y, z - 40.0})
    # (the beacon may give a first stack)
    Process.sleep(1_300)
    before = stacks(zone)
    {:ok, :damaged, _} = damage(zone, chime, player, 500)
    assert least(zone, player, 700) < @health
    assert stacks(zone) == before + 1
    assert chords(zone) == 0
  end

  test "Resonance adds up: each stack is 2% more damage taken, and the client hears of the count after the buff" do
    {zone, _boss, [player, _]} = pulled(@veteran, &only(&1, []), [{65.0, -40.0}, {-3.0, 4.0}])
    {x, y, z} = @at
    chime = spawn_unit(zone, 71_125, {x + 60.0, y, z - 40.0})
    Process.sleep(1_300)

    counts =
      for _ <- 1..4 do
        collect_packets(0)
        {:ok, :damaged, _} = damage(zone, chime, player, 500)
        packets = collect_packets_for(600)

        [%{stacks: n, cast_id: cast} | _] =
          for a <- Instance.spell_state(zone, player).auras, a.spell4_id == @resonance, do: a

        # (a stack of one is the buff itself)
        if n > 1 do
          go =
            Enum.find_index(
              packets,
              &match?({:server_spell_go, <<^cast::little-32, _::binary>>}, &1)
            )

          count =
            Enum.find_index(
              packets,
              &match?(
                {:server_spell_buffs_update,
                 <<1::little-32, ^cast::little-32, _::32, ^n::little-32>>},
                &1
              )
            )

          assert go && count && go < count, "the count of stack #{n} is read before its buff"
        end

        taken =
          for {:server_entity_properties_update, data} <- packets,
              do: :binary.part(data, byte_size(data), -4)

        <<value::little-float-32>> = List.last(taken)
        assert_in_delta value, 1.0 + 0.02 * n, 0.0001
        n
      end

    assert [n, _, _, last] = counts
    assert last == n + 3
  end

  test "her swing rings the chime before her, not the one behind her" do
    {zone, _boss, _} = pulled(@veteran, &only(&1, [], true), [{0.0, 4.0}])
    {x, y, z} = @at
    before = spawn_unit(zone, 71_125, {x + 1.0, y, z + 6.0})
    behind = spawn_unit(zone, 71_125, {x, y, z - 6.0})
    assert eventually(fn -> ringing(zone, before) end, 6_000)
    refute ringing(zone, behind)
  end

  # -- the shrine ----------------------------------------------------------------------------------

  test "the shrine: she leaps to the stone, can be hurt until the barrier stands, pushes off who is near, and the waves come" do
    {zone, boss, [near, far]} = pulled(@veteran, &only(&1, []), [{2.0, -8.0}, {0.0, 60.0}])
    to_pct(zone, boss, near, 79)
    assert phase(zone) == "r1"

    assert eventually(fn -> flat(place(zone, boss), @stone) < 1.0 end, 2_500),
           "at #{inspect(place(zone, boss))}"

    assert {:ok, :damaged, _} = damage(zone, boss, near, 1)
    assert eventually(fn -> 42_343 in casts(zone) end, 2_000)

    assert eventually(
             fn -> match?({:error, :invulnerable}, damage(zone, boss, near, 1)) end,
             4_500
           )

    assert eventually(fn -> health(zone, near) < @health - 10_000 end, 4_000),
           "the barrier's pulses"

    assert eventually(fn -> length(units(zone, @wave)) == 3 end, 4_500),
           "a wave from each crystal and one from her"

    assert length(units(zone, 71_125)) == 10
    assert health(zone, far) <= @health
    assert script_errors(zone) == []
  end

  test "a threshold passed in a shrine phase brings no second one, the next below does" do
    {zone, boss, [tank]} = pulled(@veteran, &only(&1, []), [{0.0, 5.0}])
    to_pct(zone, boss, tank, 79)
    assert phase(zone) == "r1"
    to_pct(zone, boss, tank, 50)
    Process.sleep(100)
    assert phase(zone) == "r1"

    trigger(zone, "Deadringer Shallaos", :on_timer, [{:enter_phase, "p2"}, nil])
    assert phase(zone) == "p2"
    to_pct(zone, boss, tank, 34)
    # (her Phonic Concordance puts a phase off)
    Process.sleep(2_500)
    {:ok, :damaged, _} = damage(zone, boss, tank, 1)
    Process.sleep(500)
    assert phase(zone) == "p2"
    assert Enum.count(actions(zone), &match?({_, {:timer, :leap, _}}, &1)) == 1

    to_pct(zone, boss, tank, 24)
    assert eventually(fn -> phase(zone) == "r3" end, 4_000)
  end

  test "a shrine that falls due in the middle of a cast waits for its end" do
    {zone, boss, [tank]} = pulled(@normal, &early_echo/1, [{0.0, 5.0}])
    assert eventually(fn -> 42_027 in casts(zone) end, 2_000), "the Echo's bar"
    to_pct(zone, boss, tank, 79)
    assert phase(zone) == "1"
    assert eventually(fn -> phase(zone) == "r1" end, 4_000)
  end

  test "a wave rolls along its way at 8 m/s, strikes who stands in it and nobody 20 m beside it" do
    track = 12_122
    {from, to} = Reverberation.way(track)
    {zone, boss, _} = pulled(@veteran, &only(&1, []), [{0.0, 4.0}])
    {fx, _, fz} = from
    {tx, _, tz} = to
    length = flat(from, to)
    {dx, dz} = {(tx - fx) / length, (tz - fz) / length}
    {ax, _, az} = @at
    # 25 m along the way; and 20 m to the side of that place
    on = join(zone, 11, {fx + 25 * dx - ax, fz + 25 * dz - az})
    beside = join(zone, 12, {fx + 25 * dx + 20 * dz - ax, fz + 25 * dz - 20 * dx - az})

    # (Resonance lasts while its player fights)
    {:ok, :damaged, _} = damage(zone, boss, on, 1)
    wave = spawn_unit(zone, @wave, from, keep_height: true)
    t0 = System.monotonic_time(:millisecond)
    Process.sleep(1_500)
    along = flat(place(zone, wave), from)
    seconds = (System.monotonic_time(:millisecond) - t0) / 1_000
    assert_in_delta along / seconds, Reverberation.speed(), 2.5
    assert health(zone, on) == @health, "struck before it came"
    assert least(zone, on, 3_000) < @health
    assert health(zone, beside) == @health
    assert @resonance in for(a <- Instance.spell_state(zone, on).auras, do: a.spell4_id)
    assert eventually(fn -> units(zone, @wave) == [] end, round(length / 8 * 1000))
  end

  # The arc of 42042: 20 to 28 m from its centre, 60 degrees (derived).
  defp swept?(track, {px, pz}) do
    {{ax, _, az}, {bx, _, bz}} = Reverberation.way(track)
    long = :math.sqrt((bx - ax) ** 2 + (bz - az) ** 2)
    {ux, uz} = {(bx - ax) / long, (bz - az) / long}

    Enum.any?(0..trunc(long), fn along ->
      {dx, dz} = {px - ax - ux * along, pz - az - uz * along}
      away = :math.sqrt(dx * dx + dz * dz)
      away >= 20 and away <= 28 and (dx * ux + dz * uz) / away >= :math.cos(:math.pi() / 6)
    end)
  end

  test "the ways are 14, all in the arena; a shrine phase takes each of the crystals' once and hers in turn" do
    assert length(Reverberation.tracks()) == 14
    middle = {4260.0, 0.0, -3862.0}

    for track <- Reverberation.tracks() do
      {from, to} = Reverberation.way(track)
      assert flat(from, middle) < 80 and flat(to, middle) < 80, "track #{track}"
      # (over before their spell is: 15 s)
      assert flat(from, to) / Reverberation.speed() < 15
    end

    volleys = Reverberation.volleys()
    assert Enum.map(volleys, &length/1) == [3, 3, 3, 3, 3, 3]

    assert volleys |> List.flatten() |> Enum.uniq() |> Enum.sort() ==
             Enum.sort(Reverberation.tracks())

    assert [a, b, a, b, a, b] = Enum.map(volleys, &List.last/1)
    assert a != b
  end

  # Patch 2015-02-03 took "an unintended safe zone during Reverberation" out of the arena.
  test "the waves of a phase leave no place in the arena untouched" do
    {cx, cz} = {4259.5, -3870.0}

    for x <- -32..32//4, z <- -32..32//4, x * x + z * z <= 32 * 32 do
      place = {cx + x, cz + z}
      assert Enum.any?(Reverberation.tracks(), &swept?(&1, place)), "safe at #{inspect(place)}"
    end
  end

  test "veteran: Harmonic Call stuns the group and rings every chime" do
    {zone, boss, [tank, other]} = pulled(@veteran, &only(&1, []), [{0.0, 4.0}, {0.0, 60.0}])
    to_pct(zone, boss, tank, 79)
    Process.sleep(1_500)
    trigger(zone, "Deadringer Shallaos", :on_timer, [:harmonic_call, nil])

    assert eventually(
             fn -> 0 in cc_states(zone, tank) and 0 in cc_states(zone, other) end,
             2_500
           ),
           "stunned"

    assert eventually(fn -> chords(zone) >= 10 end, 2_500)
  end

  # -- the fight -----------------------------------------------------------------------------------

  test "Phonic Concordance on veteran: back from the shrine she leaps on the player she fights and hurts them" do
    {zone, boss, [tank, other]} = pulled(@veteran, &only(&1, []), [{0.0, 30.0}, {0.0, 60.0}])

    # (a strike can be deflected: she comes back until one is not)
    assert Enum.any?(1..4, fn _ ->
             trigger(zone, "Deadringer Shallaos", :on_signal, ["back", nil])
             eventually(fn -> health(zone, tank) < @health end, 900)
           end),
           "she did not strike"

    lost = @health - health(zone, tank)

    # (a community tester took about 20,000 of it on veteran; about 18,000 here, half as much again when it is a critical)
    assert lost in 13_000..29_000

    {:ok, %{position: at}} = Instance.get_entity(zone, tank)
    assert flat(place(zone, boss), at) < 12
    assert health(zone, other) == @health
  end

  test "Phonic Concordance on normal: she comes down with her back to the player, whom only Rend hurts" do
    {zone, _boss, [tank]} = pulled(@normal, &only(&1, []), [{0.0, 8.0}])

    for _ <- 1..3 do
      before = health(zone, tank)
      leaps = Enum.count(casts(zone), &(&1 == 42_011))
      trigger(zone, "Deadringer Shallaos", :on_signal, ["back", nil])

      assert eventually(fn -> Enum.count(casts(zone), &(&1 == 42_011)) > leaps end, 1_500),
             "she did not leap"

      assert least(zone, tank, 850) == before
      assert eventually(fn -> health(zone, tank) < before end, 5_000), "Rend"
    end
  end

  test "back from the shrine she swings only once Phonic Concordance is over" do
    {zone, _boss, _} = pulled(@veteran, &only(&1, []), [{0.0, 4.0}, {0.0, 60.0}])
    trigger(zone, "Deadringer Shallaos", :on_signal, ["back", nil])
    assert_action(zone, {:auto_attack, :self, [42_008]}, 3_000)

    order =
      for {"Deadringer Shallaos", a} <- actions(zone),
          a in [{:auto_attack, :self, [42_008]}] or match?({:cast, :self, 42_011, _, _}, a),
          do: elem(a, 0)

    assert Enum.take(order, -2) == [:cast, :auto_attack]
  end

  # The client names a hit from the cast it holds: her swing strikes twice, and both read "uses Unknown" in a community
  # tester's combat log when they came as plain damage entries (type 3) after the cast's Finish.
  test "her swing's hits are announced with their cast, while the client holds it" do
    {_zone, _boss, [tank]} = pulled(@veteran, &only(&1, [], true), [{0.0, 4.0}])
    Process.sleep(6_000)
    {:messages, messages} = Process.info(self(), :messages)

    {_held, states} =
      for({:sent, op, bin, _} <- messages, do: {op, bin})
      |> Enum.reduce({MapSet.new(), []}, fn
        {:server_spell_start, <<id::little-32, _::binary>>}, {held, states} ->
          {MapSet.put(held, id), states}

        {:server_spell_finish, <<id::little-32, _::binary>>}, {held, states} ->
          {MapSet.delete(held, id), states}

        {:server_spell_effect_result_announce, bin}, {held, states} ->
          a = SpellPacketDecode.effect_result_announce(bin)

          if a.target_id == tank,
            do: {held, [a.server_unique_id in held | states]},
            else: {held, states}

        _, acc ->
          acc
      end)

    assert length(states) >= 4
    assert Enum.all?(states)
  end

  test "the beacon: on veteran Resonance is her threat list, on normal she goes by threat" do
    {zone, boss, [tank, other]} = pulled(@veteran, &only(&1, []), [{0.0, 4.0}, {0.0, 20.0}])
    {:ok, :damaged, _} = damage(zone, boss, tank, 5_000)
    {:ok, :damaged, _} = damage(zone, boss, other, 1)
    chime = spawn_unit(zone, 71_125, {4259.54, -799.45, -3860.0})

    hunted = fn ->
      {script_state(zone, "Deadringer Shallaos").beacon,
       Instance.get_creature(zone, boss).ai.target_guid}
    end

    warned = fn ->
      for {_,
           {:packet, :players,
            %{text_id: 374_734, actors: [%{token: "Beacon"}, %{token: "Stacks", value: n}]}}} <-
            actions(zone),
          do: n
    end

    # (at the pull: the tank, with the one stack it gives)
    assert eventually(fn -> hunted.() == {tank, tank} end, 3_000)
    assert warned.() == [1]

    # as many as the one she hunts are not more; the next stack is, whatever the threat (Percussion can be deflected, and
    # then gives none)
    stacks = fn guid ->
      Enum.find_value(
        Instance.spell_state(zone, guid).auras,
        0,
        &(&1.spell4_id == @resonance && &1.stacks)
      )
    end

    gains = fn guid, n ->
      Enum.any?(1..6, fn _ ->
        {:ok, :damaged, _} = damage(zone, chime, guid, 500)
        Process.sleep(600)
        stacks.(guid) == n
      end)
    end

    assert gains.(other, 1)
    Process.sleep(700)
    assert hunted.() == {tank, tank}
    assert gains.(other, 2)
    assert eventually(fn -> hunted.() == {other, other} end, 1_500)
    assert warned.() == [1, 2]

    assert gains.(tank, 3)
    assert eventually(fn -> hunted.() == {tank, tank} end, 1_500)
    assert warned.() == [1, 2, 3]

    {zone, boss, [tank, _]} = pulled(@normal, &only(&1, []), [{0.0, 4.0}, {0.0, 20.0}])
    Process.sleep(1_500)
    assert script_state(zone, "Deadringer Shallaos").beacon == nil
    assert Instance.get_creature(zone, boss).ai.target_guid == tank
  end

  test "an Echo that goes off sends three waves away from her, 20 degrees apart; an interrupted one none" do
    {zone, _boss, [_, behind]} = pulled(@normal, &early_echo/1, [{0.0, 6.0}, {0.0, -12.0}])
    assert eventually(fn -> length(units(zone, @echo_wave)) == 3 end, 5_000)
    waves = for w <- units(zone, @echo_wave), do: w.entity.guid
    Process.sleep(1_500)
    places = for w <- waves, do: place(zone, w)

    for at = {_, _, z} <- places do
      assert z > elem(@at, 2), "toward the player, at #{inspect(at)}"
      assert_in_delta flat(at, @at), 15.0, 6.0
    end

    assert health(zone, behind) == @health
    assert eventually(fn -> units(zone, @echo_wave) == [] end, 3_000)
    yaws = EchoWave.ways(0.0)
    assert_in_delta Enum.at(yaws, 2) - Enum.at(yaws, 1), 20 * :math.pi() / 180, 0.001

    {zone, _boss, _} = pulled(@veteran, &only(&1, []), [{0.0, 6.0}])
    trigger(zone, "Deadringer Shallaos", :on_interrupted, [[42_027]])
    Process.sleep(500)
    assert units(zone, @echo_wave) == []
  end

  test "her death takes the chimes, the waves and the group's Resonance" do
    {zone, boss, [tank]} = pulled(@normal, &only(&1, []), [{0.0, 4.0}])
    chime = hd(units(zone, 40_382)).entity.guid
    {:ok, :damaged, _} = damage(zone, chime, tank, 10)

    assert eventually(
             fn ->
               @resonance in for(a <- Instance.spell_state(zone, tank).auras, do: a.spell4_id)
             end,
             1_500
           )

    c = Instance.get_creature(zone, boss)
    damage(zone, boss, tank, c.entity.health)
    assert eventually(fn -> units(zone, 40_382) == [] end, 2_000)

    assert eventually(
             fn ->
               @resonance not in for(a <- Instance.spell_state(zone, tank).auras, do: a.spell4_id)
             end,
             1_500
           )

    assert script_errors(zone) == []
  end
end

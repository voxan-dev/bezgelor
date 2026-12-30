defmodule BezgelorWorld.Script.SanctuaryMinibossesTest.Listener do
  @moduledoc false
  use BezgelorWorld.Script

  @impl true
  def on_signal(:spawn, {creature_id, position, level}, _ctx),
    do: [{:spawn, creature_id, position, tag: :boss, level: level, faction: 978}]

  def on_signal(_name, _data, _ctx), do: :ok

  # Every spell a creature of the zone executed, to the test.
  @impl true
  def on_creature_spell(caster, spell4_id, hit, ctx) do
    if pid = Process.whereis(:sanctuary_minibosses_test),
      do: send(pid, {:spell, caster.creature_id, spell4_id, hit, ctx.now})

    :ok
  end
end

defmodule BezgelorWorld.Script.SanctuaryMinibossesTest do
  @moduledoc """
  The minibosses Torian, Khalee, Dareia and Moldjaw of the Sanctuary of the Swordmaiden in a real zone
  (`BezgelorWorld.ScriptCase`): which ability follows which, how often each strikes, and what an interrupt does. Their
  timings and the recordings they are read from are in the instance's JSON. Timers are shortened where a test would
  wait for them.
  """
  use BezgelorWorld.ScriptCase, async: false

  import BezgelorWorld.CombatCase, only: [cast: 4]

  alias BezgelorWorld.Script.{Encounter, Registry}
  alias BezgelorWorld.Script.SanctuaryMinibossesTest.Listener

  @torian 28_985
  @torian_vet 28_986
  @khalee 28_992
  @khalee_vet 28_993
  @dareia_vet 28_996
  @moldjaw 41_219
  @blade 54_016
  @kick 38_017
  @arena {0.0, 0.0, 0.0}

  setup do
    Process.register(self(), :sanctuary_minibosses_test)
    :ok
  end

  defp spec_for(creature_id) do
    [{_module, spec}] = Registry.lookup(:creature, creature_id)
    spec
  end

  # The kit as it is, without its melee; `first`: these abilities' first cast (ms), the others never.
  defp spec(creature_id, first) do
    spec = spec_for(creature_id)
    abilities = for a <- spec.abilities, do: %{a | first_ms: Map.get(first, a.name, 600_000)}
    %{spec | abilities: abilities, auto_attack: false, stationary: true}
  end

  defp fight(creature_id, spec, places, opts \\ []) do
    {module, _} = hd(Registry.lookup(:creature, creature_id))
    veteran = creature_id in [@torian_vet, @khalee_vet, @dareia_vet]

    zone =
      start_zone(
        instance: %{kind: :dungeon, difficulty: if(veteran, do: 1, else: 0)},
        scripts:
          [{:map, :all, Listener, nil}, {:creature, [creature_id], module, spec}] ++
            Keyword.get(opts, :scripts, [])
      )

    players =
      for {at, i} <- Enum.with_index(places) do
        guid =
          enter(zone, connection(),
            id: 7_900 + i,
            position: at,
            login: false,
            character: [level: 50, class: 1]
          )

        :ok =
          Instance.update_entity(
            zone,
            guid,
            &%{&1 | health: 100_000_000, max_health: 100_000_000}
          )

        guid
      end

    Instance.scripts(zone, {:signal_maps, :spawn, {creature_id, @arena, 50}})

    guid =
      eventually(
        fn ->
          case creatures_of(zone, creature_id, @arena, 5.0) do
            [c | _] -> c.entity.guid
            _ -> nil
          end
        end,
        3_000
      )

    assert guid, "the miniboss did not spawn: #{inspect(script_errors(zone), limit: 3)}"
    {:ok, :damaged, _} = damage(zone, guid, hd(players), 1)
    {zone, players, guid}
  end

  # The executions seen within `ms`, oldest first: `{creature_id, spell4_id, hit, at}`.
  defp spells(ms) do
    Process.sleep(ms)
    collect([])
  end

  defp collect(seen) do
    receive do
      {:spell, creature, spell, hit, at} -> collect([{creature, spell, hit, at} | seen])
      {:sent, _, _, _} -> collect(seen)
      {:connection_message, _} -> collect(seen)
    after
      0 -> Enum.reverse(seen)
    end
  end

  defp count(seen, spell), do: Enum.count(seen, &(elem(&1, 1) == spell))

  defp stunned?(zone, guid) do
    c = Instance.get_creature(zone, guid)
    BezgelorWorld.Zone.CreatureCombat.incapacitated?(c, System.monotonic_time(:millisecond))
  end

  defp armor(zone, guid), do: Instance.get_creature(zone, guid).interrupt_armor

  defp cast?(zone, spell),
    do: Enum.any?(actions(zone), &match?({_, {:cast, :self, ^spell, _}}, &1))

  defp health_pct(zone, guid, player, pct) do
    c = Instance.get_creature(zone, guid)

    {:ok, _, _} =
      damage(zone, guid, player, c.entity.health - trunc(c.entity.max_health * pct / 100))
  end

  describe "Torian" do
    test "what follows what: Sundering Surge on normal, Blade Dance on veteran, Crippling Slash after either" do
      assert Enum.map(spec_for(@torian).abilities, & &1.name) == [
               "Crippling Slash",
               "Sundering Surge"
             ]

      assert Enum.map(spec_for(@torian_vet).abilities, & &1.name) == [
               "Crippling Slash",
               "Blade Dance"
             ]

      assert spec_for(@torian).extra["next"]["Crippling Slash"] == ["Sundering Surge", 8_000]
      assert spec_for(@torian_vet).extra["next"]["Crippling Slash"] == ["Blade Dance", 7_000]
    end

    test "Crippling Slash: five dashes a second apart at players 5 m away or more, then Sundering Surge" do
      {zone, _players, _guid} =
        fight(@torian, spec(@torian, %{"Crippling Slash" => 150}), [
          {0.0, 0.0, -9.0},
          {9.0, 0.0, 0.0}
        ])

      seen = spells(9_000)
      # (43110: what a dash does to whom it strikes)
      assert count(seen, 43_110) == 5
      assert Enum.all?(for({_, 43_110, hit, _} <- seen, do: hit), &match?([_], &1))
      assert cast?(zone, 42_986), "Sundering Surge 8 s after it"
      assert script_errors(zone) == []
    end

    test "nobody 5 m away: he dashes at no one" do
      fight(@torian_vet, spec(@torian_vet, %{"Crippling Slash" => 150}), [{0.0, 0.0, -2.0}])
      seen = spells(4_000)
      assert count(seen, 63_679) >= 3
      assert count(seen, 43_086) == 0
    end

    test "Blade Dance: four blades a second fly out and go; one of a throw strikes a player; an interrupt ends it and Crippling Slash follows" do
      kit = %{spec(@torian_vet, %{"Blade Dance" => 150}) | interrupt_armor: 0}
      {zone, [player], guid} = fight(@torian_vet, kit, [{0.0, 0.0, 1.5}])
      seen = spells(4_700)

      # (they stand 1.5 m off, facing him: every throw passes them)
      throws =
        seen
        |> Enum.filter(
          &(elem(&1, 0) == @blade and elem(&1, 1) in 63_600..63_647 and elem(&1, 1) != 63_616)
        )
        |> length()

      assert throws in [12, 16]
      assert count(seen, 63_616) == div(throws, 4)

      assert zone |> creatures_of(@blade, @arena, 60.0) |> length() <= 12,
             "a blade goes after its 2 s"

      cast(zone, player, @kick, guid)
      assert eventually(fn -> stunned?(zone, guid) end, 2_000), "a Moment of Opportunity"
      after_kick = spells(3_000)
      assert count(after_kick, 63_649) <= 1, "the dance is over"
      refute cast?(zone, 63_679), "he is stunned yet"
      assert creatures_of(zone, @blade, @arena, 60.0) == []
      assert_action(zone, {:cast, :self, 63_679, _}, 3_500)
      assert script_errors(zone) == []
    end
  end

  describe "Khalee" do
    test "Immoral Collusion at 66%: not to be interrupted, then a Void Elemental that stays 10 s" do
      {zone, [player], guid} =
        fight(@khalee, spec(@khalee, %{"Immoral Collusion" => 300}), [{0.0, 0.0, -4.0}],
          scripts: [{:creature, [43_372], Encounter, spec_for(43_372)}]
        )

      assert armor(zone, guid) == 2
      health_pct(zone, guid, player, 67)
      Process.sleep(600)
      refute cast?(zone, 43_251)
      health_pct(zone, guid, player, 65)
      assert_action(zone, {:cast, :self, 43_251, _})
      assert armor(zone, guid) == -1
      assert creatures_of(zone, 43_372, @arena, 30.0) == []
      assert eventually(fn -> length(creatures_of(zone, 43_372, @arena, 30.0)) == 1 end, 3_500)
      assert armor(zone, guid) == 2
      seen = spells(9_000)
      assert count(seen, 81_652) >= 4, "Desecrating Eruptions"

      assert eventually(fn -> creatures_of(zone, 43_372, @arena, 30.0) == [] end, 2_500),
             "gone after 10 s"

      assert script_errors(zone) == []
    end

    test "veteran: the first at 84%, and Well of Life brings Tainted Radiance with it" do
      assert Enum.map(spec_for(@khalee_vet).phases, & &1.health_below) == [100, 84, 33]
      refute Enum.any?(spec_for(@khalee_vet).abilities, &(&1.name == "Tainted Radiance"))

      {_zone, _players, _guid} =
        fight(@khalee_vet, spec(@khalee_vet, %{"Well of Life" => 150}), [{0.0, 0.0, -4.0}])

      seen = spells(3_500)
      assert count(seen, 63_585) == 3
      assert count(seen, 63_588) == 1
    end
  end

  describe "Dareia" do
    test "Wicked Slash sends two blades out sideways, then one ahead; each strikes a player once" do
      {zone, _players, _guid} =
        fight(@dareia_vet, spec(@dareia_vet, %{"Wicked Slash" => 150}), [{0.0, 0.0, -12.0}])

      seen = spells(3_600)

      assert for({@blade, spell, _, _} <- seen, spell in [63_793, 63_795], uniq: true, do: spell)
             |> Enum.sort() == [63_793, 63_795]

      # (its look at her feet and its one strike)
      assert count(seen, 63_792) == 2
      assert creatures_of(zone, @blade, @arena, 60.0) == []
      assert script_errors(zone) == []
    end

    test "Warrior's Charge cannot be interrupted" do
      {zone, _players, guid} =
        fight(@dareia_vet, spec(@dareia_vet, %{"Warrior's Charge" => 150}), [{0.0, 0.0, -12.0}])

      assert_action(zone, {:cast, :self, 43_365, _})
      assert armor(zone, guid) == -1
      assert eventually(fn -> armor(zone, guid) == 2 end, 3_500)
    end
  end

  describe "Moldjaw" do
    test "one Mighty Leap is three leaps, 1.5 s apart, at someone other than his tank" do
      {zone, [_tank, other], _guid} =
        fight(@moldjaw, spec(@moldjaw, %{"Mighty Leap" => 150}), [
          {0.0, 0.0, -4.0},
          {12.0, 0.0, 0.0}
        ])

      seen = spells(6_800)
      assert Enum.count(actions(zone), &match?({_, {:cast, :self, 43_423, _}}, &1)) == 1
      landed = for {_, 43_428, [^other], at} <- seen, do: at
      # (43428 runs three steps for each leap)
      assert length(landed) == 9
      starts = landed |> Enum.chunk_every(3) |> Enum.map(&hd/1)
      assert Enum.all?(Enum.zip(starts, tl(starts)), fn {a, b} -> abs(b - a - 1_500) < 200 end)
    end

    test "Mesmerize cannot be interrupted" do
      {zone, _players, guid} =
        fight(@moldjaw, spec(@moldjaw, %{"Mesmerize" => 150}), [{0.0, 0.0, -4.0}])

      assert_action(zone, {:cast, :self, 43_430, _})
      assert armor(zone, guid) == -1
      assert eventually(fn -> armor(zone, guid) == 2 end, 4_000)
    end
  end
end

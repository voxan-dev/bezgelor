defmodule BezgelorWorld.Zone.NorthernWildsCinematicsTest do
  @moduledoc """
  The Northern Wilds' story (`BezgelorWorld.Scripts.NorthernWildsCinematics`): Sadie's death (GC174) with the last
  signal flare of "Contact with Thayd", the departure from Camp Icefury, after which the player lands in Algoroc, and
  the views of the three Explorer vistas. Before, these steps were done with no cinematic at all.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorData.Store
  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic

  alias BezgelorWorld.Cinematic.{
    NorthernWildsDeparture,
    NorthernWildsDirectSurvivors,
    NorthernWildsSadiesDeath,
    NorthernWildsSignalForHelp,
    NorthernWildsSniperSupport
  }

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Scripts.NorthernWildsCinematics

  @flares [
    {12_521, {4385.998, -744.9, -5636.93}},
    {13_150, {4367.45, -743.67, -5638.6}},
    {13_151, {4347.79, -744.5, -5636.98}}
  ]
  @landing_zone {4367.45, -743.67, -5636.0}
  @controls 27_196
  @camp {4524.0, -694.0, -5180.0}
  @viewer %{guid: 0x2000_0042, position: {4367.45, -743.67, -5636.0}, faction: 167, race: 1}
  @vistas [
    {158, NorthernWildsSignalForHelp, 9348, 14_933, {4027.6, -649.4, -5689.8}},
    {35, NorthernWildsDirectSurvivors, 9351, 9_633, {4469.2, -701.6, -5516.5}},
    {36, NorthernWildsSniperSupport, 9354, 13_300, {4614.2, -668.3, -5251.2}}
  ]
  @ended 3

  test "the script is bound to the Northern Wilds" do
    assert {NorthernWildsCinematics, nil} in Registry.lookup(:map, 426)
  end

  describe "in the zone" do
    setup do
      id = 75_300 + System.unique_integer([:positive])
      MemoryStore.reset(id)
      on_exit(fn -> MemoryStore.reset(id) end)

      zone =
        start_zone(
          world_id: 426,
          instance_id: 864_000 + System.unique_integer([:positive]),
          scripts: [{:map, :all, NorthernWildsCinematics, nil}]
        )

      {:ok, id: id, zone: zone}
    end

    test "the third signal flare, not the second, plays Sadie's death, once", %{
      id: id,
      zone: zone
    } do
      save(id, 3673, 1, [0, 0, 0, 0, 0])
      guid = exile(zone, id, @landing_zone)
      [first, second, third] = @flares
      burn(zone, guid, first)
      assert eventually(fn -> hd(quest(id, 3673).objectives) == 1 end, 5_000)
      burn(zone, guid, second)
      assert eventually(fn -> hd(quest(id, 3673).objectives) == 2 end, 5_000)
      refute_packet(:server_cinematic_notify, 500)
      assert quest(id, 3673).state == 1

      burn(zone, guid, third)

      assert <<7::little-16, 2::little-16, 92_333::little-32, 174::little-16, _::binary>> =
               await_packet(:server_cinematic_notify, 6_000)

      assert quest(id, 3673).state == 2

      await_packet(:server_cinematic_complete)

      # The ship's wreck stays out of view until the scene ends.
      wreck =
        for c <- Instance.creatures_in_range(zone, @landing_zone, 60.0, true),
            c.entity.creature_id in 13_659..13_662,
            do: c.entity.guid

      assert length(wreck) == 10
      hidden = fn -> Instance.hidden_units(zone, guid) end
      assert Enum.all?(wreck, &MapSet.member?(hidden.(), &1))
      Instance.cinematic_state(zone, guid, @ended)

      assert eventually(
               fn -> not Enum.any?(wreck, &MapSet.member?(hidden.(), &1)) end,
               3_000
             )

      # Handing the quest in does not play it again.
      {:ok, _} = Instance.quest_command(zone, guid, {:finish, 3673})
      refute_packet(:server_cinematic_notify, 500)
    end

    test "the Ship Controls play the departure, and set the player down in Algoroc when it ends",
         %{id: id, zone: zone} do
      guid = depart(zone, id)
      refute_receive {:teleport_to, _}, 1_500

      Instance.cinematic_state(zone, guid, @ended)
      assert_receive {:teleport_to, location}, 3_000
      assert location.world_id == 51
      assert location.world_zone == 23
      refute_receive {:teleport_to, _}, 500
    end

    test "a player who is gone before the departure ends is not moved later", %{
      id: id,
      zone: zone
    } do
      guid = depart(zone, id)
      Instance.remove_entity(zone, guid)
      Instance.cinematic_state(zone, guid, @ended)
      refute_receive {:teleport_to, _}, 1_000
    end

    test "a test command's departure moves nobody", %{id: id, zone: zone} do
      guid = exile(zone, id, @camp)
      :ok = Instance.scripts(zone, {:cinematic, guid, NorthernWildsDeparture})
      await_packet(:server_cinematic_complete)
      Instance.cinematic_state(zone, guid, @ended)
      refute_receive {:teleport_to, _}, 1_000
    end

    for {mission, module, _spline, duration, at} <- @vistas do
      test "reaching the vista of Explorer mission #{mission} plays #{inspect(module)}, once", %{
        id: id,
        zone: zone
      } do
        guid = exile(zone, id, unquote(Macro.escape(at)), active_path: 3, world_zone_id: 595)
        refute_packet(:server_cinematic_notify, 500)

        Instance.path_mission(zone, guid, {:progress_report, unquote(mission), 0})

        assert <<7::little-16, 2::little-16, unquote(duration)::little-32, _::binary>> =
                 await_packet(:server_cinematic_notify, 3_000)

        await_packet(:server_cinematic_complete)
        Instance.path_mission(zone, guid, {:progress_report, unquote(mission), 0})
        refute_packet(:server_cinematic_notify, 500)
      end
    end
  end

  describe "the script alone" do
    test "only the accepted quest's end plays Sadie's death" do
      hook = &NorthernWildsCinematics.on_quest_state_change(%{guid: 7}, &1, &2, &3, ctx(nil))
      actions = hook.(3673, 2, 1)
      assert {:cinematic, 7, NorthernWildsSadiesDeath} in actions

      # A client that never reports the end sees the wreck once the scene is over all the same.
      assert {:timer, {:wreck, 7}, hold, 7} = List.keyfind(actions, :timer, 0)
      assert hold > NorthernWildsSadiesDeath.duration_ms()
      shown = NorthernWildsCinematics.on_timer({:wreck, 7}, 7, ctx(nil))

      assert Enum.map(shown, fn {:show_to, 7, who} -> {:hide_from, 7, who} end) ==
               Enum.take_while(actions, &(elem(&1, 0) == :hide_from))

      assert hook.(3673, 2, nil) == :ok
      assert hook.(3673, 3, 2) == :ok
      assert hook.(3486, 2, 1) == :ok
    end

    test "other path missions have no view" do
      assert NorthernWildsCinematics.on_path_mission_complete(7, 34, ctx(nil)) == :ok
    end

    test "a client that never reports the end leaves hold_ms after the start" do
      hold = NorthernWildsCinematics.hold_ms()
      assert hold > NorthernWildsDeparture.duration_ms()

      {actions, state} = NorthernWildsCinematics.on_objective_teleport(7, 5201, ctx(nil))
      assert {:timer, {:departed, 7}, hold, 7} in actions

      {actions, state} = NorthernWildsCinematics.on_timer({:departed, 7}, 7, ctx(state))
      assert {:objective_teleport, 7, 5201} in actions
      # The report, come after all, does nothing more.
      assert NorthernWildsCinematics.on_cinematic_end(7, NorthernWildsDeparture, ctx(state)) ==
               :ok
    end
  end

  test "GC174: its actors stand at the client's place for it and play the whole scene" do
    packets = packets(NorthernWildsSadiesDeath)
    actors = actors(packets)

    assert Enum.sort(Enum.map(actors, & &1.creature2_id)) ==
             [70_271] ++ Enum.to_list(70_271..70_280) ++ [70_280, 70_283, 70_284, 71_761]

    {:ok, place} = Store.get_world_location(49_637)
    lead = NorthernWildsSadiesDeath.lead_ms()

    for actor <- actors do
      {x, y, z} = actor.position
      assert_in_delta x, place.position0, 0.01
      assert_in_delta y, place.position1, 0.01
      assert_in_delta z, place.position2, 0.01
      assert [%{visual_effect_id: 45_237, delay: ^lead} | _] = effects(packets, actor.unit_id)
    end
  end

  test "GC174: at one cut the armed soldiers take the place of the settlers with their models" do
    packets = packets(NorthernWildsSadiesDeath)
    cuts = for %World.ServerCinematicCameraAttach{delay: d} <- packets, do: d

    [swap] =
      for {settler, soldier} <- [{70_278, 70_284}, {70_279, 70_283}], uniq: true do
        {:ok, plain} = Store.get_creature_full(settler)
        {:ok, armed} = Store.get_creature_full(soldier)
        assert plain.creature2DisplayGroupId == armed.creature2DisplayGroupId
        assert plain.itemIdDisplayItemRight == 0
        assert armed.itemIdDisplayItemRight == 21

        assert [{swap, true}] = visibility(packets, settler)
        assert [{0, true}, {^swap, false}] = visibility(packets, soldier)
        swap
      end

    # After the settler's last step above the ground and before the soldier's first.
    assert swap in cuts
    lead = NorthernWildsSadiesDeath.lead_ms()
    assert swap > lead + 12_700 and swap < lead + 34_100
  end

  test "GC174: the scene, its sound and its cuts start behind the black of the opening fade" do
    lead = NorthernWildsSadiesDeath.lead_ms()
    packets = packets(NorthernWildsSadiesDeath)

    assert %{duration_start: out, duration_mid: black} =
             Enum.find(packets, &match?(%World.ServerCinematicCamera{delay: 0}, &1))

    assert out < lead and out + black == lead
    assert [0, second | _] = for(%World.ServerCinematicCameraAttach{delay: d} <- packets, do: d)
    assert second == lead + 3633
    assert length_of(packets) == lead + 89_333
  end

  test "GC174: the cameras are on the scene's camera models, one after the other" do
    packets = packets(NorthernWildsSadiesDeath)
    [rig, finale_rig] = guids(packets, 70_271)
    shots = for %World.ServerCinematicCameraAttach{} = a <- packets, do: a

    assert Enum.map(shots, & &1.attach_id) == Enum.to_list(7..39) -- [27]

    assert Enum.map(shots, & &1.parent_unit_id) ==
             List.duplicate(rig, 30) ++ [finale_rig, finale_rig]

    delays = Enum.map(shots, & &1.delay)
    assert hd(delays) == 0
    assert delays == delays |> Enum.uniq() |> Enum.sort()
    assert List.last(delays) < length_of(packets)
  end

  test "GC174: every actor starts each take at its cut; two play the last two takes without a break" do
    packets = packets(NorthernWildsSadiesDeath)
    lead = NorthernWildsSadiesDeath.lead_ms()
    cuts = for %World.ServerCinematicCameraAttach{delay: d} <- packets, d > 0, do: d
    finale = lead + 81_067
    finale_actors = for id <- [70_271, 70_280], do: packets |> guids(id) |> List.last()

    for actor <- actors(packets) do
      [whole | takes] = effects(packets, actor.unit_id)
      assert {whole.visual_effect_id, whole.delay} == {45_237, lead}

      if actor.unit_id in finale_actors do
        assert takes == []
      else
        assert Enum.map(takes, & &1.delay) == Enum.take_while(cuts, &(&1 < finale))

        assert takes |> Enum.uniq_by(& &1.visual_effect_id) |> length() == length(takes)
      end
    end

    [deadeye, finale_deadeye] = guids(packets, 70_280)
    assert [{^finale, true}] = visibility_of(packets, deadeye)
    assert [{0, true}, {^finale, false}] = visibility_of(packets, finale_deadeye)
  end

  test "both story scenes mute the game and play their own sound on the player from the start" do
    for {module, sound, start} <- [
          {NorthernWildsSadiesDeath, 50_826, NorthernWildsSadiesDeath.lead_ms()},
          {NorthernWildsDeparture, 7647, 0}
        ] do
      played = for e <- effects(packets(module), @viewer.guid), do: {e.visual_effect_id, e.delay}
      assert played == [{21_853, 0}, {sound, start}]
    end
  end

  test "the departing ships fly from where the captures have them standing, within the scene" do
    packets = packets(NorthernWildsDeparture)
    ships = actors(packets)
    assert Enum.map(ships, & &1.creature2_id) == [20_990, 20_991]

    for ship <- ships do
      guid = ship.unit_id

      assert [flight] =
               for(%World.ServerCinematicActorSpline{unit_id: ^guid} = f <- packets, do: f)

      {start, seconds} = path(flight.spline_id)
      {x, y, z} = ship.position
      {sx, sy, sz} = start
      assert_in_delta x, sx, 0.1
      assert_in_delta y, sy, 0.1
      assert_in_delta z, sz, 0.1
      assert flight.delay + seconds * 1000 < length_of(packets)

      # The engines start with the flight.
      assert [flight.delay, flight.delay] == Enum.map(effects(packets, guid), & &1.delay)
    end
  end

  test "each scene of one camera is as long as its camera's path" do
    scenes = [{NorthernWildsDeparture, 3860} | Enum.map(@vistas, &{elem(&1, 1), elem(&1, 2)})]

    for {module, spline} <- scenes do
      packets = packets(module)

      assert [%{spline_id: ^spline}] =
               for(%World.ServerCinematicCameraSpline{} = s <- packets, do: s)

      {_, seconds} = path(spline)
      assert_in_delta length_of(packets), seconds * 1000, 1
    end
  end

  test "the vistas show the world and everyone in it" do
    for {_, module, _, _, _} <- @vistas do
      packets = packets(module)
      assert actors(packets) == []

      assert [{0, true}, {0, false}] ==
               for(
                 %World.ServerCinematicActorVisibility{delay: 0} = v <- packets,
                 do: {v.unit_id, v.hide}
               )
    end
  end

  defp ctx(state), do: %BezgelorWorld.Script.Context{state: state}

  # The player at the last step of "More Important Than Revenge" uses the Ship Controls and says yes.
  defp depart(zone, id) do
    save(id, 3963, 1, [0])
    guid = exile(zone, id, @camp)
    collect_packets(200)
    Instance.activate_unit(zone, guid, unit(zone, @controls, @camp, 40.0), :cast, 1)

    <<cast_id::little-32, _::binary>> = await_packet(:server_spell_start, 3_000)
    Instance.client_side_interaction(zone, guid, cast_id, 3)
    Instance.client_side_interaction(zone, guid, cast_id, 1)

    assert <<7::little-16, 2::little-16, 26_433::little-32, _::binary>> =
             await_packet(:server_cinematic_notify, 6_000)

    guid
  end

  # One player walks from flare to flare and lights each.
  defp burn(zone, guid, {flare, {x, y, z} = at}) do
    Instance.player_moved(zone, guid, {x, y, z + 2.0}, nil)
    Instance.activate_unit(zone, guid, unit(zone, flare, at, 5.0))
  end

  defp unit(zone, creature, at, radius) do
    [unit | _] = creatures_of(zone, creature, at, radius)
    unit.entity.guid
  end

  defp exile(zone, id, position, character \\ []) do
    enter(zone, connection(),
      id: id,
      position: position,
      character: Keyword.merge([level: 6, faction_id: 167, race: 1], character),
      health: 10_000
    )
  end

  defp save(id, quest, state, objectives),
    do:
      MemoryStore.save_quest(id, %{
        id: quest,
        state: state,
        flags: 2,
        objectives: objectives,
        reset: nil
      })

  defp quest(id, quest), do: get_in(MemoryStore.dump(id), [:quests, quest])

  defp guids(packets, creature),
    do: for(%{creature2_id: ^creature} = a <- actors(packets), do: a.unit_id)

  defp visibility(packets, creature) do
    [guid] = guids(packets, creature)
    visibility_of(packets, guid)
  end

  defp visibility_of(packets, guid) do
    for %World.ServerCinematicActorVisibility{unit_id: ^guid} = v <- packets,
        do: {v.delay, v.hide}
  end

  # The first place of a Spline2 and its length in seconds.
  defp path(spline) do
    nodes = spline |> Store.get_spline_nodes() |> Enum.sort_by(& &1.ordinal)
    first = hd(nodes)
    last = List.last(nodes)
    {{first.position0, first.position1, first.position2}, last[:frameTime] || last[:frame_time]}
  end

  # (unit and effect ids count up from one build to the next: compare within one build only)
  defp packets(module), do: Cinematic.packets(module.build(@viewer), @viewer)
  defp length_of(packets), do: hd(packets).delay
  defp actors(packets), do: Enum.filter(packets, &is_struct(&1, World.ServerCinematicActorAdd))

  defp effects(packets, unit) do
    for %World.ServerCinematicVisualEffectAdd{unit_id: ^unit} = e <- packets, do: e
  end
end

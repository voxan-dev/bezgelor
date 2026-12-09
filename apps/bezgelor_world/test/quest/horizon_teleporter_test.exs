defmodule BezgelorWorld.Quest.HorizonTeleporterTest do
  @moduledoc """
  Reports 1151, 1844, 1935, 1983, 1995: "Horizon" (6959) stops at "Wait as the Teleporter is
  constructed" (QuestObjective 13760, sequential after the materials, 13759). Its only unit is the
  invisible "Building Teleporter" 36601 beside the materials; retail's wait was a server script. The
  step is done by being at the construction (designed, docs/design/designed-values.md, Quests; switch
  `construction_wait_steps`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.{MemoryStore, ObjectiveRules}

  @quest 6959
  @unit 36_601
  # Where report 1983 stood, 1 m from the materials.
  @reporter {1891.4, -737.0, -3405.6}
  # The top of the climb, 60 m from the construction.
  @away {1831.0, -737.0, -3406.0}

  setup do
    id = 75_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)
    zone = start_zone(world_id: 51, instance_id: 846_000 + System.unique_integer([:positive]))
    {:ok, id: id, zone: zone}
  end

  test "being by the construction finishes it, once the materials are in", %{id: id, zone: zone} do
    seed(id, [1, 1, 1, 1, 0])
    guid = enter(zone, connection(), id: id, position: @away, character: [level: 13])
    Instance.player_moved(zone, guid, @away, nil)
    Process.sleep(500)
    assert objectives(id) == [1, 1, 1, 1, 0]

    Instance.player_moved(zone, guid, @reporter, nil)
    assert eventually(fn -> objectives(id) == [1, 1, 1, 1, 1] end, 3_000), inspect(objectives(id))
  end

  test "not before the materials are used", %{id: id, zone: zone} do
    seed(id, [1, 1, 1, 0, 0])
    guid = enter(zone, connection(), id: id, position: @away, character: [level: 13])
    Instance.player_moved(zone, guid, @reporter, nil)
    Process.sleep(1_000)
    assert objectives(id) == [1, 1, 1, 0, 0]
  end

  test "the switch takes it out" do
    assert ObjectiveRules.approach_unit?(@unit)
    Application.put_env(:bezgelor_world, :construction_wait_steps, false)
    on_exit(fn -> Application.delete_env(:bezgelor_world, :construction_wait_steps) end)
    refute ObjectiveRules.approach_unit?(@unit)
  end

  defp seed(id, progress),
    do:
      MemoryStore.save_quest(id, %{
        id: @quest,
        state: 1,
        flags: 2,
        objectives: progress,
        reset: nil
      })

  defp objectives(id),
    do: (id |> MemoryStore.dump() |> get_in([:quests, @quest]) || %{})[:objectives]
end

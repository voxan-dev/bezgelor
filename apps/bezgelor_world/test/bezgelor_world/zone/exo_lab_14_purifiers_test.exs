defmodule BezgelorWorld.Zone.ExoLab14PurifiersTest do
  @moduledoc """
  Breaching Security (4828), "Eliminate the Purifiers inside Exo-Lab 14" (6883): the Purifiers come only once the
  Avatar Control Panel is used. Purifier Mark I steps out of its chamber, walks to the middle of the room and turns
  hostile; once it is dead, Purifier Mark II does the same (`Scripts.ExoLab14Purifiers`; a retail recording and a client
  test). A player whose panel step is done and whose Purifier step is not finds them when they come into the room.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Scripts.ExoLab14Purifiers

  @quest 4828
  @mark_1 21_009
  @mark_2 21_571
  @hostile 763
  @event 245

  setup do
    id = 70_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    # The script's timeline (12 s to Mark I, 18 s to Mark II, the walks) at a tenth of its length.
    Application.put_env(:bezgelor_world, :exo_lab_14_time_scale, 0.1)

    on_exit(fn ->
      MemoryStore.reset(id)
      Application.delete_env(:bezgelor_world, :exo_lab_14_time_scale)
    end)

    zone = start_zone(world_id: 51, instance_id: 800_000 + System.unique_integer([:positive]))
    {:ok, id: id, zone: zone}
  end

  defp quest(id, objectives),
    do:
      MemoryStore.save_quest(id, %{
        id: @quest,
        state: 1,
        flags: 2,
        objectives: objectives,
        checklist: %{},
        reset: nil
      })

  defp objective(zone, id),
    do: public_events(zone)[@event].objective_states |> Enum.find(&(&1.id == id))

  defp all(zone, creature_id),
    do: creatures_of(zone, creature_id, ExoLab14Purifiers.middle(), 80.0)

  test "no Purifier before the panel is used", %{id: id, zone: zone} do
    quest(id, [0, 0, 0])

    enter(zone, connection(),
      id: id,
      position: ExoLab14Purifiers.middle(),
      character: [level: 14],
      health: 50_000
    )

    Process.sleep(3_500)
    assert all(zone, @mark_1) == []
    assert all(zone, @mark_2) == []
  end

  test "the timeline: each Purifier appears under the avatar's beam and walks 8 s later" do
    for {phase, appear, walk} <- [{:mark_1, 12_000, 20_000}, {:mark_2, 18_000, 26_000}] do
      steps = ExoLab14Purifiers.timeline()[phase]
      assert {appear, :appear} in steps
      assert {walk, :walk} in steps
    end
  end

  test "the Purifiers have abilities besides their swings (Jabbithole's list), none held back" do
    alias BezgelorWorld.Zone.CreatureAbilityRotation

    for creature_id <- [@mark_1, @mark_2] do
      assert CreatureAbilityRotation.held_back(creature_id, []) == []
      ids = for a <- CreatureAbilityRotation.for_creature(creature_id, []), do: a.spell4_id

      assert Enum.sort(ids) == [39_430, 46_809, 46_845],
             "creature #{creature_id}: #{inspect(ids)}"
    end
  end

  test "after the panel: Mark I comes from its chamber, turns hostile in the middle; Mark II follows its death",
       %{id: id, zone: zone} do
    quest(id, [1, 0, 0])

    guid =
      enter(zone, connection(),
        id: id,
        position: ExoLab14Purifiers.middle(),
        character: [level: 14],
        health: 500_000
      )

    assert [first] =
             eventually(fn -> match?([_], all(zone, @mark_1)) and all(zone, @mark_1) end, 5_000)

    assert first.entity.faction != @hostile, "hostile before it reached the middle"
    assert eventually(fn -> public_events(zone)[@event] end, 3_000), "the event did not start"
    assert %{status: :active} = objective(zone, 4681)
    assert all(zone, @mark_2) == []

    assert eventually(
             fn -> match?([%{entity: %{faction: @hostile}}], all(zone, @mark_1)) end,
             20_000
           ),
           "Mark I did not turn hostile in the middle"

    assert %{status: :succeeded} = objective(zone, 4681)
    assert %{status: :active} = objective(zone, 978)

    [first] = all(zone, @mark_1)
    damage(zone, first.entity.guid, guid, 10_000_000)

    assert eventually(fn -> match?([_], all(zone, @mark_2)) end, 5_000),
           "Mark II did not come after Mark I died"

    assert %{status: :succeeded} = objective(zone, 978)
    assert %{status: :active} = objective(zone, 4682)

    assert eventually(
             fn -> match?([%{entity: %{faction: @hostile}}], all(zone, @mark_2)) end,
             30_000
           )

    assert %{status: :active} = objective(zone, 979)
    [second] = all(zone, @mark_2)
    damage(zone, second.entity.guid, guid, 10_000_000)

    assert eventually(fn -> match?(%{status: :active}, objective(zone, 980)) end, 5_000),
           "the panel step did not open after Mark II died"
  end

  test "a player who leaves the room mid-event fails it: the Purifiers and the avatar go, the tracker ends",
       %{id: id, zone: zone} do
    quest(id, [1, 0, 0])

    guid =
      enter(zone, connection(),
        id: id,
        position: ExoLab14Purifiers.middle(),
        character: [level: 14],
        health: 500_000
      )

    assert eventually(fn -> match?([_], all(zone, @mark_1)) end, 5_000)
    assert public_events(zone)[@event]

    # out of the lab, 160 m up at its door
    BezgelorWorld.Zone.Instance.player_relocated(
      zone,
      guid,
      {4872.0, -1063.5, -4229.0},
      {0.0, 0.0, 0.0}
    )

    assert eventually(fn -> is_nil(public_events(zone)[@event]) end, 8_000),
           "the event still runs with nobody in the room"

    assert all(zone, @mark_1) == []
  end
end

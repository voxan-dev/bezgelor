defmodule BezgelorWorld.Tutorial.DominionFlowTest do
  @moduledoc """
  The Destiny (world 1634), extrapolated from the client tables (`dominion-arkship.json`), run in
  a tutorial instance with the map script: the Cryo Awakening Protocol, the wake-up in
  Cryo-Recovery, "Rise and Shine" with its client-side last step credited by the server, and the
  tram to Mondo's Lab. Every packet is checked by the client's parser.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Scripts.TutorialMap

  @cap_start {4088.2, -7.5, -3.7}

  setup do
    id = 61_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    zone =
      start_zone(
        world_id: 1634,
        instance_id: 710_000 + System.unique_integer([:positive]),
        instance: %{kind: :tutorial, owner: {:solo, id}, difficulty: 0},
        scripts: [{:map, :all, TutorialMap, nil}]
      )

    {:ok, id: id, zone: zone}
  end

  defp state(id, q), do: ((id |> MemoryStore.dump() |> get_in([:quests, q])) || %{})[:state]

  defp await_state(id, q, expected) do
    eventually(fn -> state(id, q) == expected end, 3_000) ||
      flunk("quest #{q}: #{inspect(id |> MemoryStore.dump() |> get_in([:quests, q]))}, expected #{expected}")
  end

  defp move(zone, guid, p) do
    Instance.player_moved(zone, guid, p, nil)
    _ = Instance.info(zone)
  end

  defp unit(zone, creature_id, near, range \\ 30.0) do
    case creatures_of(zone, creature_id, near, range) do
      [c | _] -> c.entity.guid
      [] -> flunk("no creature #{creature_id} near #{inspect(near)}")
    end
  end

  defp kill(zone, guid, creature_id, near, n) do
    zone
    |> creatures_of(creature_id, near, 200.0)
    |> Enum.take(n)
    |> Enum.each(fn c ->
      move(zone, guid, c.entity.position)
      damage(zone, c.entity.guid, guid, 10_000_000)
    end)

    _ = Instance.info(zone)
  end

  defp teleported(zone, guid) do
    receive do
      {:teleport_to, %{position: p}} ->
        move(zone, guid, p)
        p
    after
      3_000 -> flunk("no teleport")
    end
  end

  defp turn_in(zone, guid, id, quest, at) do
    move(zone, guid, at)
    Instance.quest_complete(zone, guid, quest, 0, false)
    await_state(id, quest, 3)
  end

  defp take(zone, guid, id, quest, at) do
    move(zone, guid, at)
    Instance.quest_accept(zone, guid, quest)
    await_state(id, quest, 1)
  end

  test "the Destiny from the Cryo Awakening Protocol to Mondo's Lab", %{id: id, zone: zone} do
    guid = enter(zone, connection(), id: id, position: @cap_start, character: [level: 1])
    assert_action(zone, {:tutorial, ^guid, 122})

    # The Cryo Awakening Protocol: Noelia's holobots, then the wake-up in Cryo-Recovery.
    noelia = {4088.3, 5.6, -145.3}
    take(zone, guid, id, 10_108, noelia)
    kill(zone, guid, 47_436, {4088.3, 9.6, -145.3}, 10)
    await_state(id, 10_108, 2)
    Instance.quest_complete(zone, guid, 10_108, 0, false)
    {x, _, _} = teleported(zone, guid)
    assert_in_delta x, 769.3, 1.0

    # Rise and Shine: the last step (a client-side scanner animation) is credited once the talk before it is done.
    take(zone, guid, id, 6_992, {769.4, 81.0, 16.7})
    move(zone, guid, {664.6, 72.2, -63.3})
    Instance.activate_unit(zone, guid, unit(zone, 50_312, {709.8, 71.7, -77.0}, 10.0))
    Process.sleep(2_300)
    Instance.activate_unit(zone, guid, unit(zone, 54_184, {706.5, 72.1, -61.4}, 10.0))
    Process.sleep(2_300)
    kill(zone, guid, 71_087, {770.0, 72.2, -60.9}, 3)
    move(zone, guid, {764.5, 80.9, -109.6})
    Instance.entity_interact(zone, guid, unit(zone, 71_210, {764.5, 80.9, -109.6}, 10.0))
    await_state(id, 6_992, 2)
    turn_in(zone, guid, id, 6_992, {769.4, 83.4, -154.1})

    # Moving Targets: boarding the tram takes the player to the Garden of the Vigilant.
    take(zone, guid, id, 6_994, {769.4, 83.4, -154.1})
    move(zone, guid, {805.9, 89.1, -135.0})
    {_, _, z} = teleported(zone, guid)
    assert z < -1000
  end
end

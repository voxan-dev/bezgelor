defmodule BezgelorWorld.Zone.FreedScanbotTest do
  @moduledoc """
  A freed Trapped Scanbot (Creature2 25036, #1324, reports 614 and 1878, Deradune / The Hillscourge)
  is no longer interactable for the player who freed it: once the activation has counted for their
  quest, the unit is spent for them and hidden (`Zone.Instance.hide_spent_unit/3`).

  The scanbot gives quest 5697 (its Creature2 `questIdGiven00`), and a unit that gives a quest the
  player has not taken is kept in view (`gives_quest?/2`). The player of report 1878 has 5697 taken,
  so the rule that matters there is the used-unit record.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Zone.Instance

  @scanbot 25_036
  @quest_scanbots 5_697
  @world 22
  @spot {-5113.4, -959.0, -1893.0}

  setup do
    zone = start_zone(world_id: @world, instance_id: 860_000 + System.unique_integer([:positive]))
    {:ok, zone: zone}
  end

  # A Trapped Scanbot two metres from the spot: a spawn of the test unit, given the scanbot's id.
  defp scanbot(zone) do
    {:ok, guid} = Instance.spawn_creature(zone, 1, {-5111.4, -959.0, -1893.0})

    :ok =
      Instance.update_creature(zone, guid, fn c ->
        %{c | entity: %{c.entity | creature_id: @scanbot, level: 8}}
      end)

    guid
  end

  # The zone's record of a quest for the player: its objective progress and its used units.
  defp quest_record(zone, guid, quest_id) do
    {w, i} = zone
    info = :sys.get_state(Instance.via_tuple(w, i)).player_info[guid]
    get_in(info, [:quests, Access.key(:quests), quest_id])
  end

  test "the player who freed a scanbot on 5697 no longer sees it", %{zone: zone} do
    id = 72_900 + System.unique_integer([:positive])
    conn = connection()
    guid = enter(zone, conn, id: id, position: @spot, character: [level: 10, faction_id: 166])
    unit = scanbot(zone)

    {:ok, _} = Instance.quest_command(zone, guid, {:add, @quest_scanbots})
    :ok = Instance.activate_unit(zone, guid, unit)

    # Let the activation's cast run, then read what it recorded.
    Process.sleep(4_000)
    record = quest_record(zone, guid, @quest_scanbots)
    hidden = MapSet.member?(Instance.hidden_units(zone, guid), unit)

    # The activation counted once, recorded the unit as used for 8495, and the unit is spent.
    assert record.objectives == [1]
    assert [{8495, {@scanbot, _key}, _at}] = record.used_units
    assert hidden, "the freed scanbot is still in view"
  end
end

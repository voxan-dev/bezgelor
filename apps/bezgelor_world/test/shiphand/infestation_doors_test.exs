defmodule BezgelorWorld.Shiphand.InfestationDoorsTest do
  @moduledoc """
  Infestation's doors (`BezgelorWorld.Scripts.InfestationDoors`): a Creature2 22494 on each of the map's three door props
  keeps it shut; the airlock off the Blue Sparrow opens by itself when the vents are closed (retail), the way on to the
  Medical Bay when the hull breaches are sealed.
  """
  use BezgelorWorld.ScriptCase, async: false
  import BezgelorWorld.ShiphandHelpers

  alias BezgelorProtocol.Packets.World.ServerEntityCreate
  alias BezgelorWorld.Scripts.{Infestation, InfestationDoors}

  @event 95
  @door 22_494
  @proceed {0.09, -499.89, 21.03}
  # (area prop => where it stands)
  @doors %{1_070_889 => {0.01, -497.2, 100.75}, 2_209_465 => {-72.39, -512.68, 139.18}, 1_070_904 => {-34.13, -522.84, 86.57}}

  defp zone do
    # (the real world and an expedition instance: the doors are the instance document's phase 0 spawns)
    start_zone(
      world_id: 1232,
      instance_id: 891_000 + System.unique_integer([:positive]),
      instance: %{kind: :expedition, owner: {:solo, 1}},
      scripts: [
        {:map, :all, Infestation, nil},
        {:map, :all, InfestationDoors, nil},
        {:public_event, [@event], Infestation.Event, nil}
      ]
    )
  end

  defp door(zone, prop) do
    [door] = creatures_of(zone, @door, @doors[prop], 1.0)
    door
  end

  defp open?(door), do: {12, 2, 4} in ServerEntityCreate.from_creature(door).stats

  test "a door on each of the three props, shut" do
    zone = zone()
    _player = enter_sturdy(zone, connection(), position: wl(49_654), id: 7_711)

    for prop <- Map.keys(@doors) do
      create = ServerEntityCreate.from_creature(door(zone, prop))
      assert create.active_prop_id == prop
      assert create.entity_type == 4
      refute open?(door(zone, prop))
    end
  end

  test "the airlock opens when the vents are closed; the way to the Medical Bay when the breaches are sealed" do
    zone = zone()
    player = enter_sturdy(zone, connection(), position: wl(49_654), id: 7_712)
    flush()
    assert eventually(fn -> event(zone, @event) end, 3_000)

    move(zone, player, @proceed)
    await_status(zone, @event, 228, :active)
    advance(zone, @event, 228, 3)
    await_status(zone, @event, 228, :succeeded)

    assert eventually(fn -> open?(door(zone, 1_070_889)) end, 5_000)
    refute open?(door(zone, 2_209_465))
    refute open?(door(zone, 1_070_904))

    await_status(zone, @event, 1007, :active)
    advance(zone, @event, 1007, 6)
    await_status(zone, @event, 1007, :succeeded)
    assert eventually(fn -> open?(door(zone, 2_209_465)) and open?(door(zone, 1_070_904)) end, 5_000)
  end
end

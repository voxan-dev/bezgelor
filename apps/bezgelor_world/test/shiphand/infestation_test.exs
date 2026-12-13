defmodule BezgelorWorld.Shiphand.InfestationTest do
  @moduledoc """
  Infestation in a real zone instance (ScriptCase), every packet checked by the client oracle when it is available: the
  vents, the way to the medical bay with the hull breaches on it, the medical supplies, the attack on the medbay, the
  lumbering parasites and the Cyclopean Parasite; the event ends when every main objective has succeeded (no objective
  carries the completes-the-event flag).
  """
  use BezgelorWorld.ScriptCase, async: false
  import BezgelorWorld.ShiphandHelpers

  alias BezgelorProtocol.Packets.World.ServerEntityCreate
  alias BezgelorWorld.Scripts.{Infestation, InfestationShip}

  @event 95
  # Objective 1005 "Proceed onto the cargo ship" completes within 10 m of this point, a few metres ahead of the start (measured in the client).
  @proceed {0.03, -499.88, 20.49}
  # Entering the Cargo Bay here, Captain Tolben warns of the hull breaches (measured in the client).
  @cargo_bay {-57.87, -497.28, 139.00}
  # 1438 "Find the Medical Bay" completes at its door (measured in the client).
  @medbay_door {-34.41, -522.47, 87.21}

  defp zone, do: shiphand_zone(Infestation, Infestation.Event, @event)

  # (with the ship's own script: the breaches come with the walk into the Cargo Bay)
  defp ship_zone,
    do:
      start_zone(
        scripts: [
          {:map, :all, Infestation, nil},
          {:map, :all, InfestationShip, nil},
          {:public_event, [@event], Infestation.Event, nil}
        ]
      )

  test "from the Blue Sparrow's vents to the Cyclopean Parasite: gold when every optional objective is done" do
    zone = ship_zone()
    player = enter_sturdy(zone, connection(), position: wl(49_654), id: 7_701)
    flush()

    assert eventually(fn -> event(zone, @event) end, 3_000)
    for id <- [1005, 4703], do: assert(%{status: :active} = objective(zone, @event, id))
    # (the cargo, 4699, and the attack on the medbay, 4698, are the veteran mission's)
    for id <- [228, 1007, 1006, 231, 4699, 4698], do: assert(%{status: :inactive} = objective(zone, @event, id))
    assert count_of(zone, 22_493) == 0, "the vents come with their step"

    # A few steps onto the ship (retail: the first step), then the vents of the Blue Sparrow (phase 7), each on its hinged
    # vent prop of the map.
    move(zone, player, @proceed)
    await_status(zone, @event, 1005, :succeeded)
    await_status(zone, @event, 228, :active)
    assert eventually(fn -> count_of(zone, 22_493) == 3 end, 10_000)

    props =
      for c <- creatures_of(zone, 22_493, {0.0, -500.0, 50.0}, 100.0),
          do: ServerEntityCreate.from_creature(c).active_prop_id

    assert Enum.sort(props) == [1_070_941, 1_070_942, 1_070_943]

    for c <- creatures_of(zone, 22_493, {0.0, -500.0, 50.0}, 100.0),
        do: assert(Enum.any?(ServerEntityCreate.from_creature(c).stats, &match?({12, _, 4}, &1)), "created open")
    advance(zone, @event, 228, 3)
    await_status(zone, @event, 228, :succeeded)

    # Find the Medical Bay; entering the Cargo Bay, the hull breaches come in (Scripts.InfestationShip).
    await_status(zone, @event, 1438, :active)
    move(zone, player, @cargo_bay)
    await_status(zone, @event, 1007, :active)
    await_status(zone, @event, 1006, :active)
    assert eventually(fn -> count_of(zone, 36_844) == 1 and count_of(zone, 36_852) == 1 end, 5_000)
    advance(zone, @event, 1007, 6)
    await_status(zone, @event, 1007, :succeeded)
    advance(zone, @event, 1006)

    # The Medical Bay is found at its door; the supplies.
    move(zone, player, @medbay_door)
    await_status(zone, @event, 1438, :succeeded)
    await_status(zone, @event, 230, :active)
    advance(zone, @event, 230)

    # On the way back: healing the contaminated shiphands (phase 3), the cargo bay's Lumbering Parasites (phase 2) and
    # the Cyclopean Parasite (phase 6), which ends the mission. No attack on the medbay on normal.
    await_status(zone, @event, 231, :active)
    assert eventually(fn -> count_of(zone, 23_837) == 5 end, 10_000)
    advance(zone, @event, 231, 4)
    assert %{status: :inactive} = objective(zone, @event, 4698)
    await_status(zone, @event, 229, :active)
    await_status(zone, @event, 1500, :active)
    assert eventually(fn -> count_of(zone, 22_669) == 6 and count_of(zone, 26_833) == 1 end, 10_000)
    kill_all(zone, [22_669])
    await_status(zone, @event, 229, :succeeded)
    kill_all(zone, [26_833])
    assert eventually(fn -> match?(%{status: :success}, event(zone, @event)) end, 10_000)
    assert event(zone, @event).medals == %{7_701 => 3}
    assert_action(zone, {:match, :finish, :success})
    assert_packets_accepted()
  end

  test "a failed mission is reported as a failure" do
    zone = zone()
    enter_sturdy(zone, connection(), position: wl(49_654), id: 7_701)
    flush()
    assert eventually(fn -> event(zone, @event) end, 3_000)
    assert :ok = activity(zone, {:stop, @event, :failure})
    assert_action(zone, {:match, :finish, :failure})
  end

  defp map_hook(zone, hook, args), do: trigger(zone, "Infestation", hook, args)

  defp contaminations(zone, player), do: Enum.count(actions(zone), &match?({_, {:apply_aura, ^player, 42_376}}, &1))
  defp decontaminations(zone, player), do: Enum.count(actions(zone), &match?({_, {:remove_aura, ^player, 42_376}}, &1))

  describe "Level 2: what else the mission does" do
    test "an open vent contaminates whoever comes by it, until they leave or the three are closed" do
      zone = zone()
      player = enter_sturdy(zone, connection(), position: wl(49_654), id: 7_701)
      flush()
      assert eventually(fn -> event(zone, @event) end, 3_000)
      vent = {-5.154, -500.0, 30.836}

      # (the vents open with their step, after the first few metres)
      move(zone, player, @proceed)
      await_status(zone, @event, 228, :active)
      move(zone, player, vent)

      map_hook(zone, :on_timer, [{:aura, "fumes"}, nil])
      assert eventually(fn -> contaminations(zone, player) == 1 end, 3_000)

      # Bio Contamination lasts until removed: it is not put on again while the player stays.
      map_hook(zone, :on_timer, [{:aura, "fumes"}, nil])
      Process.sleep(200)
      assert contaminations(zone, player) == 1

      # out of reach of the vents (the start, 20 m from the nearest): it comes off
      move(zone, player, wl(49_654))
      map_hook(zone, :on_timer, [{:aura, "fumes"}, nil])
      assert eventually(fn -> decontaminations(zone, player) >= 1 end, 3_000)
      assert contaminations(zone, player) == 1

      # back by a vent: on again; the vents closed: off, and no more
      move(zone, player, vent)
      map_hook(zone, :on_timer, [{:aura, "fumes"}, nil])
      assert eventually(fn -> contaminations(zone, player) == 2 end, 3_000)
      off = decontaminations(zone, player)
      advance(zone, @event, 228, 3)
      await_status(zone, @event, 228, :succeeded)
      assert eventually(fn -> decontaminations(zone, player) == off + 1 end, 3_000)
      map_hook(zone, :on_timer, [{:aura, "fumes"}, nil])
      Process.sleep(200)
      assert contaminations(zone, player) == 2, "closed: no more"
    end

    test "the medical bay is attacked in waves until its fiend is dead" do
      zone = zone()
      player = enter_sturdy(zone, connection(), position: wl(49_654), id: 7_701)
      flush()
      assert eventually(fn -> event(zone, @event) end, 3_000)
      move(zone, player, wl(16_400))
      for id <- [1005, 228, 1438, 230], do: :ok = activity(zone, {:advance, @event, id, 60})
      # (on veteran Scripts.InfestationShip activates it after the supplies)
      :ok = activity(zone, {:activate, @event, 4698})
      await_status(zone, @event, 4698, :active)

      # (the phases' own packs stand there too: the waves count only what they spawned)
      standing = fn -> alive_of(zone, 36_506) + alive_of(zone, 36_505) end
      before = standing.()
      for _ <- 1..4, do: map_hook(zone, :on_timer, [{:wave, "medbay"}, nil])
      assert eventually(fn -> standing.() == before + 9 end, 5_000)
      map_hook(zone, :on_timer, [{:wave, "medbay"}, nil])
      Process.sleep(200)
      assert standing.() == before + 9, "the cap holds"

      kill_all(zone, [53_820])
      await_status(zone, @event, 4698, :succeeded)
      after_fiend = standing.()
      map_hook(zone, :on_timer, [{:wave, "medbay"}, nil])
      Process.sleep(200)
      assert standing.() == after_fiend, "the fiend is dead: no more"
    end
  end
end

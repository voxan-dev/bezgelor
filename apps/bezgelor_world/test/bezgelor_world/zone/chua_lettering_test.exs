defmodule BezgelorWorld.Zone.ChuaLetteringTest do
  @moduledoc """
  The Chuas that write "DRED" on the client's test island (`BezgelorWorld.Scripts.ChuaLettering`) and the cinematic
  that films them.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ChuaLettering, as: Film
  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Scripts.ChuaLettering

  @viewer %{guid: 0x2000_0042, position: {-3629.148, -911.0, -6216.758}, faction: 166, race: 13}
  @lies_down 5_600

  test "the script is bound to the test island" do
    assert {ChuaLettering, nil} in Registry.lookup(:map, 1346)
  end

  test "seen from the south, the places spell DRED" do
    assert picture(Enum.map(ChuaLettering.chuas(), & &1.to)) == """
           ####. ####. ##### ####.
           #...# #...# #.... #...#
           #...# #...# #.... #...#
           #...# ####. ####. #...#
           #...# #.#.. #.... #...#
           #...# #..#. #.... #...#
           ####. #...# ##### ####.
           """
  end

  test "there are as many Chuas as dots, and none stands in another, before or after the walk" do
    chuas = ChuaLettering.chuas()
    assert length(chuas) == 72

    for key <- [:from, :to] do
      spots = Enum.map(chuas, & &1[key])

      for {a, i} <- Enum.with_index(spots),
          b <- Enum.drop(spots, i + 1),
          do: assert(apart(a, b) > 1.2)
    end

    # The line-up is behind the word, out of the way of the first letters.
    assert Enum.max(for %{from: {_, _, z}} <- chuas, do: z) <
             Enum.min(for %{to: {_, _, z}} <- chuas, do: z) - 3
  end

  test "all lie before the film ends" do
    assert Enum.max(Enum.map(ChuaLettering.chuas(), & &1.lie_at)) + @lies_down + 1_500 <
             Film.duration_ms()
  end

  test "the film shows the zone but not the viewer, and every shot has its place and its target before its cut" do
    packets = Film.build(@viewer) |> Cinematic.packets(@viewer)
    guid = @viewer.guid

    shown = for %World.ServerCinematicActorVisibility{} = v <- packets, do: {v.unit_id, v.hide}
    assert {guid, true} in shown
    assert List.last(for {0, hide} <- shown, do: hide) == false

    shots =
      Enum.filter(
        packets,
        &(&1.__struct__ in [
            World.ServerCinematicCameraPosVel,
            World.ServerCinematicCameraTransition
          ])
      )

    for [place, target, cut] <- Enum.chunk_every(shots, 3) do
      assert %World.ServerCinematicCameraPosVel{target: false, delay: at} = place
      assert %World.ServerCinematicCameraPosVel{target: true, delay: ^at} = target
      assert %World.ServerCinematicCameraTransition{delay: ^at} = cut
    end
  end

  test "dred lines them up, they walk to their places and lie there, and dred_off takes them away" do
    zone =
      start_zone(
        world_id: 1346,
        instance_id: 1_346_000 + System.unique_integer([:positive]),
        scripts: [{:map, :all, ChuaLettering, nil}]
      )

    enter(zone, connection(), position: ChuaLettering.center())
    chuas = ChuaLettering.chuas()

    signal(zone, "dred")
    assert eventually(fn -> length(positions(zone)) == 72 end, 2_000)
    assert_places(zone, Enum.map(chuas, & &1.from))
    await_packet(:server_cinematic_notify, 6_000)

    lying = Enum.max(Enum.map(chuas, & &1.lie_at)) + 1_500
    sent = collect_packets(lying)
    assert_places(zone, Enum.map(chuas, & &1.to))

    laid = for {:server_entity_stand_state, <<guid::little-32, _::binary>>} <- sent, do: guid
    assert length(Enum.uniq(laid)) == 72
    assert script_errors(zone) == []

    # Nobody gets up and walks home.
    Process.sleep(4_000)
    assert_places(zone, Enum.map(chuas, & &1.to))

    # Again from the start, with no one doubled.
    signal(zone, "dred")
    assert eventually(fn -> places?(zone, Enum.map(chuas, & &1.from)) end, 2_000)

    signal(zone, "dred_off")
    assert eventually(fn -> positions(zone) == [] end, 2_000)
    refute_packet(:server_cinematic_notify, 4_000)
  end

  defp signal(zone, name),
    do:
      Instance.scripts(
        zone,
        {:signal_maps, name, %{gm: player_guid(), position: ChuaLettering.center()}}
      )

  defp positions(zone) do
    ids = MapSet.new(ChuaLettering.chuas(), & &1.creature)

    for c <- Instance.creatures_in_range(zone, ChuaLettering.center(), 100.0, true),
        c.entity.creature_id in ids,
        do: c.entity.position
  end

  defp assert_places(zone, spots),
    do: assert(places?(zone, spots), "not in place: #{inspect(positions(zone), limit: 10)}")

  defp places?(zone, spots) do
    now = positions(zone)

    length(now) == length(spots) and
      Enum.all?(spots, fn s -> Enum.any?(now, &(apart(&1, s) < 0.2)) end)
  end

  defp apart({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) ** 2 + (y1 - y2) ** 2 + (z1 - z2) ** 2)

  # The camera looks along -Z: right is +X, down is +Z. One place is 1.3 m.
  defp picture(spots) do
    {cx, _, cz} = ChuaLettering.center()

    dots =
      MapSet.new(spots, fn {x, _, z} ->
        {round((x - cx) / 1.3) + 11, round((z - cz) / 1.3) + 3}
      end)

    for row <- 0..6, into: "" do
      Enum.map_join(0..22, fn column ->
        cond do
          rem(column, 6) == 5 -> " "
          {column, row} in dots -> "#"
          true -> "."
        end
      end) <> "\n"
    end
  end
end

defmodule BezgelorWorld.Zone.DieGrauenLetteringTest do
  @moduledoc """
  The players' races that write "DIE GRAUEN" in Western Grimvault (`BezgelorWorld.Scripts.DieGrauenLettering`) and the
  cinematic that films them.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.DieGrauenLettering, as: Film
  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Scripts.DieGrauenLettering

  @viewer %{guid: 0x2000_0042, position: {144.0, -890.25, -4266.25}, faction: 166, race: 13}
  @black_and_white 46_412

  test "the script is bound to the world of Grimvault" do
    assert {DieGrauenLettering, nil} in Registry.lookup(:map, 1061)
  end

  test "seen from the north, the places spell DIE GRAUEN" do
    assert picture(Enum.map(DieGrauenLettering.figures(DieGrauenLettering.stage()), & &1.to)) ==
             """
             ..........####..###.#####..........
             ..........#...#..#..#..............
             ..........#...#..#..#..............
             ..........#...#..#..####...........
             ..........#...#..#..#..............
             ..........#...#..#..#..............
             ..........####..###.#####..........
             ...................................
             ...................................
             .###..####...###..#...#.#####.#...#
             #...#.#...#.#...#.#...#.#.....#...#
             #.....#...#.#...#.#...#.#.....##..#
             #.###.####..#####.#...#.####..#.#.#
             #...#.#.#...#...#.#...#.#.....#..##
             #...#.#..#..#...#.#...#.#.....#...#
             .###..#...#.#...#..###..#####.#...#
             """
  end

  test "the front rank has each race and sex once, and there are as many of the one as of the other" do
    figures = DieGrauenLettering.figures(DieGrauenLettering.stage())
    assert length(figures) == 150

    front = figures |> Enum.take(15) |> Enum.map(& &1.creature)
    assert length(Enum.uniq(front)) == 15
    assert Enum.all?(Enum.frequencies_by(figures, & &1.creature), fn {_, n} -> n == 10 end)
  end

  test "none stands in another, before or after the run" do
    figures = DieGrauenLettering.figures(DieGrauenLettering.stage())

    for key <- [:from, :to] do
      spots = Enum.map(figures, & &1[key])

      for {a, i} <- Enum.with_index(spots),
          b <- Enum.drop(spots, i + 1),
          do: assert(apart(a, b) > 1.4)
    end

    # The words end before the floor strip, and the line-up begins behind it.
    assert Enum.all?(figures, fn %{to: {_, _, z}} -> z < -4_254 and z > -4_279 end)
    assert Enum.all?(figures, fn %{from: {_, _, z}} -> z > -4_243 and z < -4_227 end)
  end

  test "each is in place before it kneels, and all kneel before the colour goes" do
    figures = DieGrauenLettering.figures(DieGrauenLettering.stage())

    assert Enum.max(Enum.map(figures, & &1.turn_at)) + 300 <
             Enum.min(Enum.map(figures, & &1.kneel_at))

    assert Enum.max(Enum.map(figures, & &1.kneel_at)) < Film.black_and_white_at()
    assert Film.black_and_white_at() + 5_000 < Film.duration_ms()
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

    assert length(shots) == 15

    for [place, target, cut] <- Enum.chunk_every(shots, 3) do
      assert %World.ServerCinematicCameraPosVel{target: false, delay: at} = place
      assert %World.ServerCinematicCameraPosVel{target: true, delay: ^at} = target
      assert %World.ServerCinematicCameraTransition{delay: ^at} = cut
    end
  end

  test "the last shot goes on where the one before it has got to" do
    packets = Film.build(@viewer) |> Cinematic.packets(@viewer)

    [rise, rise_target, last, last_target] =
      packets
      |> Enum.filter(&is_struct(&1, World.ServerCinematicCameraPosVel))
      |> Enum.take(-4)

    for {before, later} <- [{rise, last}, {rise_target, last_target}] do
      seconds = (later.delay - before.delay) / 1000
      {x, y, z} = before.position
      {vx, vy, vz} = before.velocity
      reached = {x + vx * seconds, y + vy * seconds, z + vz * seconds}
      assert apart(reached, later.position) < 0.01
    end
  end

  test "the picture is black and white from the end of the kneeling to the end of the film, and no longer" do
    packets = Film.build(@viewer) |> Cinematic.packets(@viewer)

    assert [effect] =
             Enum.filter(packets, &(Map.get(&1, :visual_effect_id) == @black_and_white))

    assert effect.delay == Film.black_and_white_at()
    assert effect.remove_on_camera_end

    assert [%{delay: ending}] =
             Enum.filter(
               packets,
               &(is_struct(&1, World.ServerCinematicVisualEffectEnd) and
                   &1.visual_effect_unique_id == effect.visual_effect_unique_id)
             )

    assert ending == Film.duration_ms()
  end

  @tag timeout: 90_000
  test "grauen lines them up, they run to their places and kneel there, and grauen_off takes them away" do
    zone =
      start_zone(
        world_id: 1061,
        instance_id: 1_061_000 + System.unique_integer([:positive]),
        scripts: [{:map, :all, DieGrauenLettering, nil}]
      )

    enter(zone, connection(), position: DieGrauenLettering.stage().center)
    figures = DieGrauenLettering.figures(DieGrauenLettering.stage())

    signal(zone, "grauen")
    assert eventually(fn -> length(positions(zone)) == 150 end, 3_000)
    assert_places(zone, Enum.map(figures, & &1.from))
    await_packet(:server_cinematic_notify, 7_000)

    kneeling = Enum.max(Enum.map(figures, & &1.kneel_at)) + 1_500
    sent = collect_packets_for(kneeling)
    assert_places(zone, Enum.map(figures, & &1.to))

    knelt = for {:server_entity_stand_state, <<guid::little-32, _::binary>>} <- sent, do: guid
    assert length(Enum.uniq(knelt)) == 150
    assert script_errors(zone) == []

    # Nobody gets up and walks home.
    Process.sleep(4_000)
    assert_places(zone, Enum.map(figures, & &1.to))

    # Again from the start, with no one doubled.
    signal(zone, "grauen")
    assert eventually(fn -> places?(zone, Enum.map(figures, & &1.from)) end, 3_000)

    signal(zone, "grauen_off")
    assert eventually(fn -> positions(zone) == [] end, 2_000)
    refute List.keymember?(collect_packets_for(5_000), :server_cinematic_notify, 0)
  end

  defp signal(zone, name),
    do:
      Instance.scripts(
        zone,
        {:signal_maps, name, %{gm: player_guid(), position: DieGrauenLettering.stage().center}}
      )

  defp positions(zone) do
    ids = MapSet.new(DieGrauenLettering.figures(DieGrauenLettering.stage()), & &1.creature)

    for c <- Instance.creatures_in_range(zone, DieGrauenLettering.stage().center, 100.0, true),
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

  # The camera looks along +Z: right is -X, down is -Z.
  defp picture(spots) do
    {cx, _, cz} = DieGrauenLettering.stage().center

    dots =
      MapSet.new(spots, fn {x, _, z} ->
        {round((cx - x) / DieGrauenLettering.stage().dot + 17),
         round((cz - z) / DieGrauenLettering.stage().dot + 7.5)}
      end)

    for row <- 0..15, into: "" do
      Enum.map_join(0..34, &if({&1, row} in dots, do: "#", else: ".")) <> "\n"
    end
  end
end

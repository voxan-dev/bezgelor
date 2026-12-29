defmodule BezgelorWorld.Zone.DieGrauenAvatusTest do
  @moduledoc """
  "DIE GRAUEN" before Avatus in the Datascape (`BezgelorWorld.Scripts.DieGrauenAvatus`) and the cinematic that films it. What
  it shares with the show in Grimvault is in `BezgelorWorld.Zone.DieGrauenLetteringTest`.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.DieGrauenAvatus, as: Film
  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Scripts.{DieGrauenAvatus, DieGrauenLettering}

  @viewer %{guid: 0x2000_0042, position: {618.2, -198.9, -216.2}, faction: 166, race: 13}
  @onlooker 45_484
  @avatus_at {618.2, -198.66, -174.2}
  @lamps [49_497, 28_935]

  test "the script is bound to the Datascape, beside the raid's own" do
    bound = Registry.lookup(:map, 1333)
    assert {DieGrauenAvatus, nil} in bound
    assert length(bound) > 1
  end

  test "the words are those of Grimvault, their rows further apart" do
    %{center: {_, _, z1}, row: row1} = grimvault = DieGrauenLettering.stage()
    %{center: {_, _, z2}, row: row2} = here = DieGrauenAvatus.stage()

    rows = fn stage, middle, row ->
      for %{to: {_, _, z}, creature: c} <- DieGrauenLettering.figures(stage),
          do: {c, round((z - middle) / row * 2)}
    end

    assert rows.(grimvault, z1, row1) == rows.(here, z2, row2)
  end

  test "all stay on the flat floor between Avatus' rim and the edge of the platform, and the words are before him" do
    {ax, _, az} = @avatus_at

    for %{from: from, to: to} <- figures(), {x, _, z} <- [from, to] do
      from_him = :math.sqrt((x - ax) ** 2 + (z - az) ** 2)
      assert from_him > 20 and from_him < 105
      assert z < az
    end
  end

  test "each is in place before it kneels, and all kneel before Avatus laughs and the colour goes" do
    assert Enum.max(Enum.map(figures(), & &1.turn_at)) + 300 <
             Enum.min(Enum.map(figures(), & &1.kneel_at))

    assert Enum.max(Enum.map(figures(), & &1.kneel_at)) < Film.laughter_at()
    assert Film.laughter_at() < Film.black_and_white_at()
    assert Film.black_and_white_at() + 5_000 < Film.duration_ms()
  end

  test "the last picture holds all the words, from the first to the last of it" do
    {at, place, looks_at} = List.last(Film.shots())
    {cx, _, cz} = DieGrauenAvatus.stage().center

    for ms <- [0, Film.duration_ms() - at], %{to: {x, _, z}} <- figures() do
      {right, up} = seen(moved(place, ms), moved(looks_at, ms), {cx - x, 0.0, cz - z})
      assert abs(right) < 0.9 and abs(up) < 0.8
    end
  end

  test "the colour goes, then the light, and one sky ends where the next begins" do
    packets = Film.build(@viewer) |> Cinematic.packets(@viewer)

    added =
      for %World.ServerCinematicVisualEffectAdd{} = e <- packets,
          do: {e.visual_effect_id, e.delay}

    assert {46_494, Film.black_and_white_at()} in added
    assert {38_084, Film.dark_at()} in added

    ended = for %World.ServerCinematicVisualEffectEnd{} = e <- packets, do: e.delay
    assert Film.dark_at() in ended
    assert Film.black_and_white_at() + 3_000 < Film.dark_at()
    assert Film.dark_at() + 4_000 < Film.duration_ms()
  end

  @tag timeout: 90_000
  test "grauen brings Avatus and the figures, who write the words before him, and grauen_off takes all away" do
    zone =
      start_zone(
        world_id: 1333,
        instance_id: 1_333_000 + System.unique_integer([:positive]),
        scripts: [{:map, :all, DieGrauenAvatus, nil}]
      )

    enter(zone, connection(), position: DieGrauenAvatus.stage().center)

    signal(zone, "grauen")
    assert eventually(fn -> length(positions(zone)) == 150 end, 3_000)
    assert [at] = avatus(zone)

    # To the client they are scenery: no nameplate, no pick, no use (uiFlags 0x4000, 0x80, 0x20).
    scenery =
      for {:server_unit_flags, <<guid::little-32, _::32, ui::little-32>>} <-
            collect_packets_for(1_000),
          Bitwise.band(ui, 0x40A0) == 0x40A0,
          uniq: true,
          do: guid

    assert length(scenery) == 151
    assert apart(at, @avatus_at) < 0.2
    await_packet(:server_cinematic_notify, 7_000)

    # To the end of his second call.
    sent = collect_packets_for(Film.laughter_at() + 2_500)
    now = positions(zone)

    for %{to: to} <- figures(),
        do: assert(Enum.any?(now, &(apart(&1, to) < 0.2)), "nobody at #{inspect(to)}")

    # Under each a light: a cone and a ring.
    assert length(positions(zone, @lamps)) == 300

    # 150 kneel, and Avatus calls out and stands again.
    posed = for {:server_entity_stand_state, <<guid::little-32, _::binary>>} <- sent, do: guid
    assert length(Enum.uniq(posed)) == 151
    assert Enum.max(Map.values(Enum.frequencies(posed))) == 4
    assert script_errors(zone) == []

    # Again from the start, with no one doubled.
    signal(zone, "grauen")

    assert eventually(
             fn -> length(positions(zone)) == 150 and length(avatus(zone)) == 1 end,
             3_000
           )

    signal(zone, "grauen_off")

    assert eventually(
             fn ->
               positions(zone) == [] and avatus(zone) == [] and positions(zone, @lamps) == []
             end,
             2_000
           )

    refute List.keymember?(collect_packets_for(5_000), :server_cinematic_notify, 0)
  end

  defp figures, do: DieGrauenLettering.figures(DieGrauenAvatus.stage())

  defp signal(zone, name),
    do:
      Instance.scripts(
        zone,
        {:signal_maps, name, %{gm: player_guid(), position: DieGrauenAvatus.stage().center}}
      )

  defp positions(zone), do: positions(zone, MapSet.new(figures(), & &1.creature))
  defp avatus(zone), do: positions(zone, [@onlooker])

  defp positions(zone, ids) do
    for c <- Instance.creatures_in_range(zone, DieGrauenAvatus.stage().center, 150.0, true),
        c.entity.creature_id in ids,
        do: c.entity.position
  end

  defp moved({{x, y, z}, {vx, vy, vz}}, ms),
    do: {x + vx * ms / 1000, y + vy * ms / 1000, z + vz * ms / 1000}

  # Where a point is in a 16:9 picture (-1 to 1 each way) of the client's camera, 30 degrees high.
  defp seen({_, y1, z1}, {_, y2, z2}, {px, py, pz}) do
    length = :math.sqrt((y2 - y1) ** 2 + (z2 - z1) ** 2)
    {fy, fz} = {(y2 - y1) / length, (z2 - z1) / length}
    far = (py - y1) * fy + (pz - z1) * fz
    half = far * :math.tan(:math.pi() / 12)
    {px / (half * 16 / 9), ((py - y1) * -fz + (pz - z1) * fy) / half}
  end

  defp apart({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) ** 2 + (y1 - y2) ** 2 + (z1 - z2) ** 2)
end

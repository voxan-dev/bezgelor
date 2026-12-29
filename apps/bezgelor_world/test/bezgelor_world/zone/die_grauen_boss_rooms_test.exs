defmodule BezgelorWorld.Zone.DieGrauenBossRoomsTest do
  @moduledoc """
  "DIE GRAUEN" on the platforms of Experiment X-89 (`BezgelorWorld.Scripts.DieGrauenX89`) and on the ice of the Datascape
  (`BezgelorWorld.Scripts.DieGrauenIce`), and the cinematics that film it. What they share with the show in Grimvault is in
  `BezgelorWorld.Zone.DieGrauenLetteringTest`.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic
  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Scripts.{DieGrauenAvatus, DieGrauenIce, DieGrauenLettering, DieGrauenX89}

  @viewer %{guid: 0x2000_0042, position: {0.0, 0.0, 0.0}, faction: 166, race: 13}
  @lamps [49_497, 28_935]

  for {script, world, onlooker, count} <- [
        {DieGrauenX89, 1462, 78_107, 1},
        {DieGrauenIce, 1333, 62_289, 2}
      ] do
    describe inspect(script) do
      @describetag script: script, world: world, onlooker: onlooker, count: count

      test "is bound to its world, beside the raid's own", %{script: script, world: world} do
        bound = Registry.lookup(:map, world)
        assert {script, nil} in bound
        assert length(bound) > 1
      end

      test "all kneel in place before the onlookers call and the colour goes", %{script: script} do
        %{film: film} = stage = script.stage()
        figures = DieGrauenLettering.figures(stage)

        assert Enum.max(Enum.map(figures, & &1.turn_at)) + 300 <
                 Enum.min(Enum.map(figures, & &1.kneel_at))

        assert Enum.max(Enum.map(figures, & &1.kneel_at)) < film.shout_at()
        assert film.shout_at() in stage.calls
        assert film.shout_at() < film.black_and_white_at()
        assert film.black_and_white_at() + 5_000 < film.duration_ms()
      end

      test "the last picture is the one before Avatus, whose test holds all the words", %{
        script: script
      } do
        {_, place, looks_at} = List.last(script.stage().film.shots())
        {_, avatus_place, avatus_looks_at} = List.last(DieGrauenAvatus.stage().film.shots())
        assert {place, looks_at} == {avatus_place, avatus_looks_at}

        assert Map.take(script.stage(), [:dot, :row]) ==
                 Map.take(DieGrauenAvatus.stage(), [:dot, :row])
      end

      test "the film ends in black and white, one sky after the other", %{script: script} do
        film = script.stage().film
        packets = film.build(@viewer) |> Cinematic.packets(@viewer)

        added =
          for %World.ServerCinematicVisualEffectAdd{} = e <- packets,
              do: {e.visual_effect_id, e.delay}

        assert {38_084, film.black_and_white_at()} in added
        ended = for %World.ServerCinematicVisualEffectEnd{} = e <- packets, do: e.delay
        assert film.black_and_white_at() in ended
      end

      @tag timeout: 90_000
      test "grauen brings all, who write the words, and grauen_off takes all away", tags do
        %{script: script, world: world, onlooker: onlooker, count: count} = tags
        %{center: {x, y, z} = center, film: film} = stage = script.stage()
        figures = DieGrauenLettering.figures(stage)
        ids = MapSet.new(figures, & &1.creature)

        zone =
          start_zone(
            world_id: world,
            instance_id: world * 1_000 + System.unique_integer([:positive]),
            scripts: [{:map, :all, script, nil}]
          )

        enter(zone, connection(), position: center)

        # From another room of the world, nothing.
        signal(zone, "grauen", {x + 1_000.0, y, z})
        signal(zone, "grauen", center)
        assert eventually(fn -> length(positions(zone, center, ids)) == 150 end, 3_000)
        assert length(positions(zone, center, [onlooker])) == count
        await_packet(:server_cinematic_notify, 7_000)

        sent = collect_packets_for(film.shout_at() + 2_500)
        now = positions(zone, center, ids)

        for %{to: to} <- figures,
            do: assert(Enum.any?(now, &(apart(&1, to) < 0.2)), "nobody at #{inspect(to)}")

        assert length(positions(zone, center, @lamps)) == 300

        posed = for {:server_entity_stand_state, <<guid::little-32, _::binary>>} <- sent, do: guid
        assert length(Enum.uniq(posed)) == 150 + count
        assert Enum.max(Map.values(Enum.frequencies(posed))) == 4
        assert script_errors(zone) == []

        signal(zone, "grauen_off", center)
        all = Enum.concat([ids, @lamps, [onlooker]])
        assert eventually(fn -> positions(zone, center, all) == [] end, 2_000)
      end
    end
  end

  test "the Datascape's two rooms do not hear each other" do
    ice = DieGrauenIce.stage()
    avatus = DieGrauenAvatus.stage()

    assert DieGrauenLettering.here?(%{position: ice.center}, ice)
    refute DieGrauenLettering.here?(%{position: ice.center}, avatus)
    refute DieGrauenLettering.here?(%{position: avatus.center}, ice)
  end

  defp signal(zone, name, position),
    do: Instance.scripts(zone, {:signal_maps, name, %{gm: player_guid(), position: position}})

  defp positions(zone, center, ids) do
    for c <- Instance.creatures_in_range(zone, center, 150.0, true),
        c.entity.creature_id in ids,
        do: c.entity.position
  end

  defp apart({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) ** 2 + (y1 - y2) ** 2 + (z1 - z2) ** 2)
end

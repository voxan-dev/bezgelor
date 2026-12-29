defmodule BezgelorWorld.Zone.DungeonFinaleTest do
  @moduledoc """
  Five players who kill a dungeon's last boss (`BezgelorWorld.Scripts.DungeonFinale`), and the cinematic that films them.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic
  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Scripts.DungeonFinale

  @viewer %{guid: 0x2000_0042, position: {0.0, 0.0, 0.0}, faction: 166, race: 13}
  @worlds [3173, 382, 1336, 1263, 1271, 2980, 3522]

  test "it is bound to each dungeon, one tier each" do
    assert Enum.sort(Map.keys(DungeonFinale.stages())) == Enum.sort(@worlds)
    assert Enum.map(@worlds, &DungeonFinale.stage(&1).tier) == Enum.to_list(1..7)
    for world <- @worlds, do: assert({DungeonFinale, nil} in Registry.lookup(:map, world))
  end

  test "the same five bodies fight everywhere, each time with another weapon and another armour" do
    parties = Enum.map(@worlds, &DungeonFinale.take(DungeonFinale.stage(&1)))

    for fighters <- Enum.zip_with(parties, & &1) do
      assert length(Enum.uniq_by(fighters, & &1.body)) == 1
      assert length(Enum.uniq_by(fighters, & &1.creature)) == 7
      assert length(Enum.uniq_by(fighters, & &1.outfit)) == 7
    end
  end

  test "each take has its own places, free ones, nobody in another" do
    for world <- @worlds do
      stage = DungeonFinale.stage(world)
      takes = for _ <- 1..200, do: DungeonFinale.take(stage)
      assert length(Enum.uniq_by(takes, fn fighters -> Enum.map(fighters, & &1.from) end)) > 190

      for fighters <- takes, key <- [:from, :to] do
        places = Enum.map(fighters, & &1[key])
        assert Enum.all?(places, &(&1 in (stage.near ++ stage.far)))
        assert length(places) == 5

        for {a, i} <- Enum.with_index(places),
            {b, j} <- Enum.with_index(places),
            i < j,
            do: assert(apart(a, b) >= 1.9)
      end

      runs = for fighters <- takes, f <- fighters, do: f.from != f.to
      assert Enum.count(runs, & &1) > 0.9 * length(runs)

      for fighters <- takes,
          %{casts: casts} <- fighters,
          {at, _} <- casts,
          do: assert(at < DungeonFinale.kill_at())
    end
  end

  test "no two dungeons are filmed alike" do
    assert length(Enum.uniq_by(@worlds, &DungeonFinale.stage(&1).shots)) == 7
  end

  for world <- @worlds do
    describe "world #{world}" do
      @describetag world: world

      test "the film is 12.5 s in four shots, on the zone's units without the viewer", %{
        world: world
      } do
        stage = DungeonFinale.stage(world)
        packets = stage.film.build(@viewer) |> Cinematic.packets(@viewer)
        assert stage.film.duration_ms() == 12_500

        cameras = for %World.ServerCinematicCameraPosVel{} = c <- packets, do: c
        assert length(cameras) == 8
        assert Enum.map(cameras, & &1.delay) == [0, 0, 2_800, 2_800, 5_400, 5_400, 8_000, 8_000]

        for %{position: {x, y, z}} <- cameras do
          {bx, by, bz} = stage.center
          assert :math.sqrt((x - bx) ** 2 + (z - bz) ** 2) < 40
          assert y - by >= 1.0
        end

        hidden =
          for %World.ServerCinematicActorVisibility{delay: 1} = v <- packets,
              do: {v.unit_id, v.hide}

        assert Enum.sort(hidden) == [{0, false}, {@viewer.guid, true}]
        assert DungeonFinale.kill_at() < stage.film.duration_ms()
      end

      @tag timeout: 60_000
      test "endboss: they fight, the boss falls, and endboss_off takes all away", %{world: world} do
        stage = DungeonFinale.stage(world)
        fighters = DungeonFinale.take(stage)
        {x, y, z} = stage.center

        zone =
          start_zone(
            world_id: world,
            instance_id: world * 1_000 + System.unique_integer([:positive]),
            scripts: [{:map, :all, DungeonFinale, nil}]
          )

        enter(zone, connection(), position: {x + 3.0, y, z + 3.0})
        signal(zone, "endboss", stage.center)
        signal(zone, "endboss", stage.center)

        cast = [stage.boss.creature | Enum.map(fighters, & &1.creature)]
        assert eventually(fn -> length(units(zone, stage, cast)) == 6 end, 3_000)

        units = units(zone, stage, cast)

        start = Map.new(units, &{&1.creature_id, &1.position})

        for fighter <- fighters do
          entity = Enum.find(units, &(&1.creature_id == fighter.creature))
          assert entity.display_info == fighter.body
          assert entity.outfit_info == fighter.outfit
        end

        sent = collect_packets_for(DungeonFinale.load_ms() + DungeonFinale.kill_at() + 600)
        assert Enum.count(sent, &match?({:server_cinematic_start, _}, &1)) == 1

        # Every spell of theirs was cast, none refused.
        spells =
          for {:server_spell_start, <<_::32, id::binary-size(3), _::binary>>} <- sent,
              do: spell4(id)

        wanted =
          Enum.map(stage.strikes, &elem(&1, 1)) ++
            for %{casts: casts} <- fighters, {_, spell} <- casts, do: spell

        assert wanted -- spells == []

        boss = Enum.find(units(zone, stage, cast), &(&1.creature_id == stage.boss.creature))
        assert boss == nil or boss.health == 0

        # Nobody but the boss was hurt.
        for e <- units(zone, stage, cast),
            e.creature_id != stage.boss.creature,
            do: assert(e.health == e.max_health)

        cheers = collect_packets_for(3_000)
        assert Enum.count(cheers, &match?({:server_emote, _}, &1)) >= 5
        # They ran.
        moved =
          for e <- units(zone, stage, cast),
              e.creature_id != stage.boss.creature,
              do: apart(e.position, start[e.creature_id])

        assert Enum.count(moved, &(&1 > 2)) >= 3
        assert script_errors(zone) == []

        signal(zone, "endboss_off", stage.center)
        assert eventually(fn -> units(zone, stage, cast) == [] end, 3_000)
      end
    end
  end

  defp spell4(<<id::little-24>>), do: Bitwise.band(id, 0x3FFFF)

  defp signal(zone, name, position),
    do: Instance.scripts(zone, {:signal_maps, name, %{gm: player_guid(), position: position}})

  defp apart({x, _, z}, {to_x, _, to_z}), do: :math.sqrt((x - to_x) ** 2 + (z - to_z) ** 2)

  defp units(zone, stage, ids) do
    for c <- Instance.creatures_in_range(zone, stage.center, 40.0, true),
        c.entity.creature_id in ids,
        do: c.entity
  end
end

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
    parties = Enum.map(@worlds, &DungeonFinale.fighters(DungeonFinale.stage(&1)))

    for fighters <- Enum.zip_with(parties, & &1) do
      assert length(Enum.uniq_by(fighters, & &1.body)) == 1
      assert length(Enum.uniq_by(fighters, & &1.creature)) == 7
      assert length(Enum.uniq_by(fighters, & &1.outfit)) == 7
    end
  end

  test "the fighters stand on the near side of the boss, in its reach" do
    for world <- @worlds do
      stage = DungeonFinale.stage(world)
      {bx, by, bz} = stage.center
      {ax, _, az} = DungeonFinale.turned(stage, {0, 0, 1})

      for %{place: {x, y, z}} <- DungeonFinale.fighters(stage) do
        assert (x - bx) * ax + (z - bz) * az < 0
        assert :math.sqrt((x - bx) ** 2 + (z - bz) ** 2) < stage.reach + 6
        assert abs(y - by) < 0.6
      end
    end
  end

  for world <- @worlds do
    describe "world #{world}" do
      @describetag world: world

      test "the film is 7.5 s in three shots, on the zone's units without the viewer", %{
        world: world
      } do
        stage = DungeonFinale.stage(world)
        packets = stage.film.build(@viewer) |> Cinematic.packets(@viewer)
        assert stage.film.duration_ms() == 7_500

        cameras = for %World.ServerCinematicCameraPosVel{} = c <- packets, do: c
        assert length(cameras) == 6
        assert Enum.map(cameras, & &1.delay) == [0, 0, 2_300, 2_300, 4_200, 4_200]

        for %{position: {x, y, z}} <- cameras do
          {bx, by, bz} = stage.center
          assert :math.sqrt((x - bx) ** 2 + (z - bz) ** 2) < 40
          assert y - by > 1.0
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
        fighters = DungeonFinale.fighters(stage)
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

        cheers = collect_packets_for(2_500)
        assert Enum.count(cheers, &match?({:server_emote, _}, &1)) >= 5
        assert script_errors(zone) == []

        signal(zone, "endboss_off", stage.center)
        assert eventually(fn -> units(zone, stage, cast) == [] end, 3_000)
      end
    end
  end

  defp spell4(<<id::little-24>>), do: Bitwise.band(id, 0x3FFFF)

  defp signal(zone, name, position),
    do: Instance.scripts(zone, {:signal_maps, name, %{gm: player_guid(), position: position}})

  defp units(zone, stage, ids) do
    for c <- Instance.creatures_in_range(zone, stage.center, 40.0, true),
        c.entity.creature_id in ids,
        do: c.entity
  end
end

defmodule BezgelorWorld.Zone.NorthernWildsSadiePreloadTest do
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Scripts.NorthernWildsSadiePreload, as: Preload

  test "the models stand below the place first, then the scene plays once" do
    zone = start_zone(world_id: 426, scripts: [{:map, [426], Preload, nil}])
    enter(zone, connection(), position: {4367.0, -743.0, -5636.0})
    :ok = Instance.scripts(zone, {:signal_maps, "sadie", %{gm: player_guid(), position: nil}})

    below = fn ->
      for c <- Instance.creatures_in_range(zone, {4353.0, -807.0, -5594.0}, 20.0, true),
          c.entity.creature_id in Preload.models(),
          do: {c.entity.creature_id, elem(c.entity.position, 1)}
    end

    assert eventually(fn -> length(below.()) == length(Preload.models()) end, 5_000)
    assert Enum.all?(below.(), fn {_id, y} -> y < -800.0 end)
    refute_packet(:server_cinematic_notify, 5_000)

    assert <<7::little-16, 2::little-16, 92_333::little-32, 174::little-16, _::binary>> =
             await_packet(:server_cinematic_notify, 10_000)

    :ok = Instance.scripts(zone, {:signal_maps, "sadie_off", %{gm: player_guid(), position: nil}})
    assert eventually(fn -> below.() == [] end, 5_000)
  end
end

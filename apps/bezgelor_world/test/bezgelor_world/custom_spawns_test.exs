defmodule BezgelorWorld.CustomSpawnsTest do
  @moduledoc "The server's own spawns and moves (`BezgelorData.CustomSpawns`) as the zones read them."
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorWorld.DesignedSpawns

  @doc_json %{
    "spawns" => [
      %{
        "id" => "s-1",
        "world_id" => 870,
        "creature_id" => 24_491,
        "position" => [1, 2, 3],
        "respawn_time_ms" => 60_000,
        "provenance" => "guess",
        "basis" => "test"
      },
      %{
        "id" => "s-2",
        "world_id" => 22,
        "creature_id" => 7,
        "position" => [0.0, 0.0, 0.0],
        "level" => 12,
        "faction1" => 219,
        "provenance" => "guess",
        "basis" => "test"
      }
    ],
    "moves" => [
      %{
        "id" => "m-1",
        "world_id" => 870,
        "creature_id" => 5,
        "from" => [1, 1, 1],
        "retire" => true,
        "provenance" => "guess",
        "basis" => "test"
      }
    ]
  }

  test "spawn entries become spawn definitions of their world, marked as the server's own" do
    {spawns, moves} = DesignedSpawns.parse_custom(@doc_json)

    assert [
             %{
               custom_id: "s-1",
               creature_id: 24_491,
               position: [1.0, 2.0, 3.0],
               designed: true,
               entity_type: 10,
               respawn_time_ms: 60_000,
               stat_overrides: [],
               stand_in: false,
               label: "test"
             } = s1
           ] = spawns[870]

    assert [%{custom_id: "s-2", faction1: 219, stat_overrides: [%{stat_id: 10, value: 12.0}]}] =
             spawns[22]

    assert is_integer(s1.custom_rev)
    assert [%{creature_id: 5, retire: true}] = moves[870]
  end

  test "a changed entry gets another revision, an unchanged one the same" do
    {a, _} = DesignedSpawns.parse_custom(@doc_json)
    changed = update_in(@doc_json, ["spawns", Access.at(0), "position"], fn _ -> [9, 9, 9] end)
    {b, _} = DesignedSpawns.parse_custom(changed)
    refute hd(a[870]).custom_rev == hd(b[870]).custom_rev
    assert hd(a[22]).custom_rev == hd(b[22]).custom_rev
  end
end

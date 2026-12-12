defmodule BezgelorWorld.Zone.ExoLab14SpawnsTest do
  @moduledoc """
  Exo-Lab 14 (Algoroc, world 51): "Breaching Security" (4828) and "Caged Science" (5261). Every objective of both
  quests has the one map marker WorldLocation2 37190, the lab's door on the surface (4872.1, -1063.5, -4229.0). The
  designed spawns stood the Avatar Control Panel (22115), Purifier Mark I (21009), Purifier Mark II (21571) and the
  four Cage Panels (35249) in a heap on that marker, about 160 m above the lab the players are sent into, whose floor
  is at y -1222 to -1229 (the captured Security Avatar 23836 and Eldan Data Terminal 18414).

  The generator's correction (CORRECTED_PLACES in tools/designed_spawns/generate.py) stands each where Jabbithole's
  users saw it inside the lab: the panel at (5036, -1229, -4218), the Cage Panels in two pairs by the Eldan Cages. The
  Purifiers have no designed spawn: `Scripts.ExoLab14Purifiers` brings them once the panel is used. The four Eldan Cages (23556) and an XAS
  Scientist in each (23437-23439, shown until Caged Science is done) stand where Jabbithole saw them
  (designed_scenery.json); a client test found the cages missing.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Zone.Creatures

  @algoroc 51
  @door [4872.068, -1063.542, -4228.964]

  # Jabbithole's sightings (x, z), rounded to the unit as Jabbithole stores them.
  @avatar_panel {22_115, [{5036, -4218}]}
  @cage_panels {35_249, [{5170, -4190}, {5172, -4191}, {5172, -4227}, {5174, -4226}]}

  @cages [{5165, -4187}, {5177, -4194}, {5179, -4222}, {5168, -4232}]

  defp dist(a, b),
    do: a |> Enum.zip(b) |> Enum.map(fn {x, y} -> (x - y) ** 2 end) |> Enum.sum() |> :math.sqrt()

  defp spawns(defs, creature_id), do: for(d <- defs, d.creature_id == creature_id, do: d.position)

  test "the quests' units stand inside the lab where Jabbithole's users saw them, none at the door" do
    {:ok, defs, _designed} = Creatures.world_spawn_defs(@algoroc)

    for {creature_id, seen} <- [@avatar_panel, @cage_panels] do
      positions = spawns(defs, creature_id)
      assert length(positions) == length(seen), "creature #{creature_id}: #{inspect(positions)}"

      for [x, y, z] = position <- positions do
        assert y < -1200, "creature #{creature_id} at #{inspect(position)} is not down in the lab"
        assert dist(position, @door) > 150

        assert Enum.any?(seen, fn {sx, sz} -> abs(x - sx) <= 1 and abs(z - sz) <= 1 end),
               "creature #{creature_id} at #{inspect(position)} is not where Jabbithole saw it"
      end
    end
  end

  test "each Cage Panel stands at its own place: four places for the four the step counts" do
    {:ok, defs, _designed} = Creatures.world_spawn_defs(@algoroc)
    {creature_id, seen} = @cage_panels
    places = defs |> spawns(creature_id) |> Enum.map(fn [x, _y, z] -> {round(x), round(z)} end)
    assert Enum.sort(places) == Enum.sort(seen)
  end

  test "the four Eldan Cages stand where Jabbithole saw them, each with an XAS Scientist in it" do
    {:ok, defs, _designed} = Creatures.world_spawn_defs(@algoroc)
    at = fn ids -> defs |> Enum.filter(&(&1.creature_id in ids)) |> Enum.map(fn %{position: [x, _y, z]} -> {round(x), round(z)} end) end
    assert Enum.sort(at.([23_556])) == Enum.sort(@cages)
    assert Enum.sort(at.([23_437, 23_438, 23_439])) == Enum.sort(@cages)
  end

  test "the upper floor has its datacube and its journal where Jabbithole saw them" do
    {:ok, defs, _designed} = Creatures.world_spawn_defs(@algoroc)

    for {creature_id, {sx, sz}} <- [{21_908, {5087, -4243}}, {37_256, {5103, -4183}}] do
      assert [[x, y, z]] = spawns(defs, creature_id)
      assert y > -1210 and y < -1205, "creature #{creature_id} is not on the upper floor"
      assert round(x) == sx and round(z) == sz
    end
  end

  test "no Purifier stands in the lab before the panel is used" do
    {:ok, defs, _designed} = Creatures.world_spawn_defs(@algoroc)
    assert spawns(defs, 21_009) == []
    assert spawns(defs, 21_571) == []
  end
end

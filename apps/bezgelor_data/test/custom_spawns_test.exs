defmodule BezgelorData.CustomSpawnsTest do
  @moduledoc "The server's own spawns and moves (`priv/custom/spawns.json`), as the content editor writes them."
  use ExUnit.Case, async: false
  @moduletag :no_client_data

  alias BezgelorData.CustomSpawns

  @spawn %{
    "id" => "s-1",
    "world_id" => 870,
    "creature_id" => 24_491,
    "position" => [-7663.98, -942.842, -683.979],
    "rotation" => [1.5708, 0.0, 0.0],
    "respawn_time_ms" => 300_000,
    "provenance" => "guess",
    "basis" => "A vendor for the test server"
  }

  @move %{
    "id" => "m-1",
    "world_id" => 870,
    "creature_id" => 39_962,
    "from" => [-8022.099, -920.558, -1275.31],
    "retire" => true,
    "provenance" => "guess",
    "basis" => "A duplicate"
  }

  setup do
    dir = Path.join(System.tmp_dir!(), "custom_spawns_#{System.unique_integer([:positive])}")
    previous = Application.get_env(:bezgelor_data, :custom_dir)
    Application.put_env(:bezgelor_data, :custom_dir, dir)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:bezgelor_data, :custom_dir, previous),
        else: Application.delete_env(:bezgelor_data, :custom_dir)

      File.rm_rf(dir)
    end)

    %{dir: dir}
  end

  test "a missing file is an empty document" do
    assert CustomSpawns.read() == {:ok, CustomSpawns.empty()}
  end

  test "the server's file is a valid document (entries the editor wrote included)" do
    path = Path.join([:code.priv_dir(:bezgelor_data), "custom", "spawns.json"])
    assert {:ok, %{"spawns" => spawns, "moves" => moves} = doc} =
             path |> File.read!() |> Jason.decode()

    assert is_list(spawns) and is_list(moves)
    assert CustomSpawns.problems(doc) == []
  end

  test "write then read gives the same entries, in the project's layout" do
    doc = %{"spawns" => [@spawn], "moves" => [@move]}
    assert :ok = CustomSpawns.write(doc)
    assert {:ok, ^doc} = CustomSpawns.read()

    text = File.read!(CustomSpawns.path())
    assert text =~ ~s(\n "spawns": [\n  {\n   "id": "s-1",\n   "world_id": 870,)
    assert String.ends_with?(text, "}\n")
    # Fields in a fixed order: the id first, provenance and basis last.
    [spawn_text | _] = String.split(text, ~s("moves"))
    assert :binary.match(spawn_text, ~s("id")) < :binary.match(spawn_text, ~s("creature_id"))

    assert :binary.match(spawn_text, ~s("respawn_time_ms")) <
             :binary.match(spawn_text, ~s("basis"))
  end

  test "an entry without a basis, a provenance or a position is refused, and nothing is written" do
    bad =
      @spawn
      |> Map.delete("basis")
      |> Map.put("provenance", "sure")
      |> Map.put("position", [1, 2])

    assert {:error, problems} = CustomSpawns.write(%{"spawns" => [bad], "moves" => []})
    assert Enum.any?(problems, &(&1 =~ "basis"))
    assert Enum.any?(problems, &(&1 =~ "provenance"))
    assert Enum.any?(problems, &(&1 =~ "position"))
    refute File.exists?(CustomSpawns.path())
  end

  test "a move needs a target or retire; ids are unique" do
    assert [_ | _] = CustomSpawns.move_problems(Map.delete(@move, "retire"))

    assert [] =
             CustomSpawns.move_problems(
               @move
               |> Map.delete("retire")
               |> Map.put("to", [1.0, 2.0, 3.0])
             )

    assert ["id \"s-1\" is used 2 times"] =
             CustomSpawns.problems(%{"spawns" => [@spawn, @spawn], "moves" => []})
  end

  test "put replaces an entry by id or adds it; delete takes it out" do
    doc = CustomSpawns.put(CustomSpawns.empty(), "spawns", @spawn)
    doc = CustomSpawns.put(doc, "spawns", Map.put(@spawn, "level", 20))
    assert [%{"level" => 20}] = doc["spawns"]
    id = CustomSpawns.new_id(doc, :spawn)
    assert "s-" <> _ = id
    refute id == "s-1"
    assert CustomSpawns.delete(doc, "s-1") == CustomSpawns.empty()
  end
end

defmodule BezgelorWorld.Script.PlaceTest do
  @moduledoc """
  `/c place`: a unit is moved and turned by a step on each axis (pitch and roll tip it and stay through the other
  words), `copy` gives its place as one line of data, and `place_data/3` answers the Field Kit's Place window with the
  same facts. The unit's own position and rotation are read back from the zone after each word, so the test measures
  where it stands, not what the reply says.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.FieldKit.{Protocol, Requests}
  alias BezgelorWorld.Script.Commands

  @at {4157.45, -744.21, -5536.05}

  setup do
    zone = start_zone()
    {world_id, _instance} = zone
    player = enter(zone, connection(), position: @at, id: 9_116)
    {:ok, guid} = Instance.spawn_creature(zone, 1, @at)
    Instance.set_target(zone, player, guid)

    # (the placings are noted in .tmp/places/world-<id>.json of the working directory, or the temporary directory)
    on_exit(fn ->
      for dir <- [Path.join(File.cwd!(), ".tmp/places"), System.tmp_dir!()],
          do: File.rm(Path.join(dir, "world-#{world_id}.json"))
    end)

    {:ok, zone: zone, player: player, guid: guid}
  end

  defp creature(zone, guid), do: Instance.get_creature(zone, guid).entity
  defp degrees(radians), do: radians * 180 / :math.pi()

  describe "copy_text/2" do
    @unit %{creature_id: 123, position: [-84.0, -488.0, 103.2], yaw: 180.0, pitch: -40.0, roll: 30.0}

    test "JSON gives the spawn line in degrees, tilt only when the unit is tipped" do
      assert Commands.copy_text(@unit, "json") ==
               ~s({"creature_id": 123, "position": [-84.0, -488.0, 103.2], "yaw": 180.0, "pitch": -40.0, "roll": 30.0})

      assert Commands.copy_text(%{@unit | pitch: 0.0, roll: 0.0}, "json") ==
               ~s({"creature_id": 123, "position": [-84.0, -488.0, 103.2], "yaw": 180.0})

      # (a line a data file takes back)
      assert %{"creature_id" => 123, "position" => [-84.0, -488.0, 103.2], "pitch" => -40.0} =
               Jason.decode!(Commands.copy_text(@unit, "json"))
    end

    test "Elixir gives the map a script's spawn takes, in radians" do
      assert Commands.copy_text(@unit, "elixir") ==
               "%{at: {-84.0, -488.0, 103.2}, yaw: 3.1416, pitch: -0.6981, roll: 0.5236}"

      assert Commands.copy_text(%{@unit | pitch: 0.0, roll: 0.0}, "elixir") == "%{at: {-84.0, -488.0, 103.2}, yaw: 3.1416}"
      # (it reads back as code: the same numbers)
      assert {%{at: {-84.0, -488.0, 103.2}, yaw: 3.1416}, _} = Code.eval_string(Commands.copy_text(%{@unit | pitch: 0.0, roll: 0.0}, "elixir"))
    end
  end

  describe "nudge" do
    test "x, y and z move the unit by metres; the zone has it there", %{zone: zone, player: player, guid: guid} do
      {x, y, z} = @at

      assert {:unit, %{position: [nx, ny, nz]}} = Commands.place_data(["nudge", "x", "1.5"], zone, player)
      assert_in_delta nx, x + 1.5, 0.01
      assert_in_delta ny, y, 0.01
      assert_in_delta nz, z, 0.01

      Commands.place_data(["nudge", "y", "-2"], zone, player)
      Commands.place_data(["nudge", "z", "0.25"], zone, player)
      {ex, ey, ez} = creature(zone, guid).position
      assert_in_delta ex, x + 1.5, 0.001
      assert_in_delta ey, y - 2.0, 0.001
      assert_in_delta ez, z + 0.25, 0.001
    end

    test "yaw, pitch and roll turn it by degrees; a tipped unit is in the Free movement mode", %{zone: zone, player: player, guid: guid} do
      assert {:unit, %{yaw: 90.0, pitch: 0.0, roll: 0.0, mode: "walk"}} = Commands.place_data(["nudge", "yaw", "90"], zone, player)
      assert {:unit, %{pitch: -40.0, mode: "free"}} = Commands.place_data(["nudge", "pitch", "-40"], zone, player)
      assert {:unit, %{roll: 30.0, pitch: -40.0, yaw: 90.0, mode: "free"}} = Commands.place_data(["nudge", "roll", "30"], zone, player)

      {yaw, pitch, roll} = creature(zone, guid).rotation
      assert_in_delta degrees(yaw), 90.0, 0.01
      assert_in_delta degrees(pitch), -40.0, 0.01
      assert_in_delta degrees(roll), 30.0, 0.01
    end

    test "a tipped unit keeps its pitch and roll when it is moved or turned", %{zone: zone, player: player, guid: guid} do
      Commands.place_data(["nudge", "pitch", "25"], zone, player)
      Commands.place_data(["nudge", "x", "3"], zone, player)
      Commands.place_data(["nudge", "yaw", "10"], zone, player)

      {_yaw, pitch, roll} = creature(zone, guid).rotation
      assert_in_delta degrees(pitch), 25.0, 0.01
      assert_in_delta roll, 0.0, 0.0001
    end

    test "show moves nothing and notes nothing; a nudge is noted with its tilt", %{zone: zone, player: player} do
      assert {:unit, %{position: position}} = Commands.place_data(["show"], zone, player)
      assert position == Enum.map(Tuple.to_list(@at), &Float.round(&1, 2))
      assert {:placed, []} = Commands.place_data(["list"], zone, player)

      Commands.place_data(["nudge", "roll", "15"], zone, player)
      assert {:placed, [%{"creature_id" => 1, "roll" => 15.0, "pitch" => 0.0}]} = Commands.place_data(["list"], zone, player)
    end
  end

  describe "copy" do
    test "the typed word answers with the line, and moves nothing", %{zone: zone, player: player, guid: guid} do
      Commands.place(["nudge", "pitch", "-40"], zone, player)
      before = creature(zone, guid)

      assert Commands.place(["copy"], zone, player) =~ ~s("creature_id": 1, "position": [)
      assert Commands.place(["copy", "json"], zone, player) =~ ~s("pitch": -40.0)
      assert Commands.place(["copy", "elixir"], zone, player) =~ ~r/^%\{at: \{[-\d.]+, [-\d.]+, [-\d.]+\}, yaw: [-\d.]+, pitch: -0\.6981\}$/
      assert creature(zone, guid).position == before.position
      assert creature(zone, guid).rotation == before.rotation
    end

    test "an unknown format is the usage", %{zone: zone, player: player} do
      assert Commands.place(["copy", "yaml"], zone, player) =~ "Usage: /c place"
    end

    test "the Field Kit's answer carries what the copy gives", %{zone: zone, player: player} do
      assert {:unit, unit} = Commands.place_data(["copy", "json"], zone, player)
      assert unit.creature_id == 1 and unit.guid != nil and unit.mode == "walk"
    end
  end

  describe "who is placed" do
    test "without a target the answer is an error, not a guess", %{zone: zone, player: player} do
      Instance.set_target(zone, player, 0)
      assert {:error, :no_target} = Commands.place_data(["show"], zone, player)
      assert Commands.place(["show"], zone, player) == "Target a creature first."
    end

    test "near lists the units around the player, nearest first; pick makes one the unit", %{zone: zone, player: player, guid: guid} do
      {x, y, z} = @at
      {:ok, other} = Instance.spawn_creature(zone, 1, {x + 5.0, y, z})
      Instance.set_target(zone, player, 0)

      assert {:near, [%{guid: ^guid, distance: d1}, %{guid: ^other, distance: d2}]} = Commands.place_data(["near", "20"], zone, player)
      assert d1 < d2

      assert {:unit, %{guid: ^other}} = Commands.place_data(["pick", "#{other}"], zone, player)
      assert {:unit, %{guid: ^other}} = Commands.place_data(["nudge", "z", "1"], zone, player)
      assert {:text, "Placing your target again."} = Commands.place_data(["pick"], zone, player)
    end

    test "the usage names copy and the tilt words", %{zone: zone, player: player} do
      assert {:text, usage} = Commands.place_data(["sideways"], zone, player)
      assert usage =~ "pitch" and usage =~ "copy [json|elixir]"
    end
  end

  describe "the Field Kit's answers" do
    # What the Place window receives: each answer goes out as the add-on's JSON.
    defp wire({:ok, data, lines}), do: Protocol.ok(7, data, lines) |> Jason.decode!()
    defp wire({:error, code, message, extra}), do: Protocol.error(7, code, message, extra) |> Jason.decode!()

    test "a unit: its state and both copy lines", %{zone: zone, player: player, guid: guid} do
      Commands.place_data(["nudge", "pitch", "-40"], zone, player)

      assert %{"ok" => true, "data" => %{"kind" => "unit", "unit" => unit, "copy" => copy}, "lines" => [line]} =
               ["show"] |> Commands.place_data(zone, player) |> Requests.place_outcome() |> wire()

      assert %{"guid" => ^guid, "creature_id" => 1, "pitch" => -40.0, "roll" => roll, "mode" => "free"} = unit
      assert roll == 0
      assert [_, _, _] = unit["position"]
      assert copy["json"] == line and copy["json"] =~ ~s("pitch": -40.0)
      assert copy["elixir"] =~ "pitch: -0.6981"
    end

    test "the units near: twelve at most, with their distance", %{zone: zone, player: player} do
      {x, y, z} = @at
      for n <- 1..14, do: Instance.spawn_creature(zone, 1, {x + n * 1.0, y, z})

      assert %{"ok" => true, "data" => %{"kind" => "near", "units" => units}} =
               ["near", "50"] |> Commands.place_data(zone, player) |> Requests.place_outcome() |> wire()

      assert length(units) == 12
      assert Enum.all?(units, &(is_integer(&1["guid"]) and is_number(&1["distance"]) and length(&1["position"]) == 3))
      assert units == Enum.sort_by(units, & &1["distance"])
    end

    test "the list of placed units: one line each, in both forms", %{zone: zone, player: player} do
      Commands.place_data(["nudge", "roll", "15"], zone, player)

      assert %{"ok" => true, "data" => %{"kind" => "list", "count" => 1, "copy" => copy}} =
               ["list"] |> Commands.place_data(zone, player) |> Requests.place_outcome() |> wire()

      assert copy["json"] =~ ~s("roll": 15.0) and copy["elixir"] =~ "roll: 0.2618"
      refute copy["json"] =~ "\n"
    end

    test "nothing to place is the error the window shows", %{zone: zone, player: player} do
      Instance.set_target(zone, player, 0)

      assert %{"ok" => false, "error" => %{"code" => "no_target", "message" => message}} =
               ["show"] |> Commands.place_data(zone, player) |> Requests.place_outcome() |> wire()

      assert message =~ "Target a creature first"
    end
  end
end

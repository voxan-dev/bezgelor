defmodule BezgelorWorld.BuilderTest do
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorWorld.Builder
  alias BezgelorWorld.CommandPermissions

  describe "moved/6" do
    test "forward is the way the player faces, (-sin yaw, -cos yaw)" do
      {[x, y, z], rot} = Builder.moved([0.0, 0.0, 0.0], [0.0, 0.0, 0.0], "forward", 2.0, 0.0, 0.0)
      assert_in_delta x, 0.0, 1.0e-9
      assert y == 0.0
      assert_in_delta z, -2.0, 1.0e-9
      assert rot == [0.0, 0.0, 0.0]

      {[x, _, z], _} =
        Builder.moved([0.0, 0.0, 0.0], [0.0, 0.0, 0.0], "forward", 1.0, 0.0, :math.pi() / 2)

      assert_in_delta x, -1.0, 1.0e-9
      assert_in_delta z, 0.0, 1.0e-9
    end

    test "back, left and right are the opposite and the sides of forward; up and down change only y" do
      {back, _} = Builder.moved([0.0, 0.0, 0.0], [0.0, 0.0, 0.0], "back", 1.0, 0.0, 0.0)
      {left, _} = Builder.moved([0.0, 0.0, 0.0], [0.0, 0.0, 0.0], "left", 1.0, 0.0, 0.0)
      {right, _} = Builder.moved([0.0, 0.0, 0.0], [0.0, 0.0, 0.0], "right", 1.0, 0.0, 0.0)
      {up, _} = Builder.moved([0.0, 0.0, 0.0], [0.0, 0.0, 0.0], "up", 0.5, 0.0, 0.0)
      assert_in_delta Enum.at(back, 2), 1.0, 1.0e-9
      assert_in_delta Enum.at(left, 0) + Enum.at(right, 0), 0.0, 1.0e-9
      assert_in_delta abs(Enum.at(right, 0)), 1.0, 1.0e-9
      assert up == [0.0, 0.5, 0.0]
    end

    test "turns change yaw, pitch or roll and stay within -pi..pi" do
      {_, [yaw, _, _]} =
        Builder.moved([0.0, 0.0, 0.0], [3.0, 0.0, 0.0], "yaw_left", 0.0, 90.0, 0.0)

      assert yaw < 0 and yaw > -:math.pi()

      {_, [y2, pitch, _]} =
        Builder.moved([0.0, 0.0, 0.0], [0.0, 0.0, 0.0], "pitch_up", 0.0, 15.0, 0.0)

      assert y2 == 0.0
      assert_in_delta pitch, 15 * :math.pi() / 180, 1.0e-9
    end
  end

  test "ref/1 accepts a spawn id or a creature and position, nothing else" do
    assert {:ok, %{"spawn" => "s-1"}} = Builder.ref(%{"spawn" => "s-1"})

    assert {:ok, %{"creature_id" => 5, "from" => [1.0, 2.0, 3.0]}} =
             Builder.ref(%{"creature_id" => 5, "from" => [1, 2, 3]})

    assert :error = Builder.ref(%{"creature_id" => 0, "from" => [1, 2, 3]})
    assert :error = Builder.ref(%{"spawn" => ""})
    assert :error = Builder.ref("s-1")
  end

  test "/c build: looking needs content.view, changing content.edit" do
    assert CommandPermissions.required(~w(build scan)) == "content.view"
    assert CommandPermissions.required(~w(build search bench)) == "content.view"
    assert CommandPermissions.required(~w(build move forward)) == "content.edit"
    assert CommandPermissions.required(~w(build place 5)) == "content.edit"
    assert CommandPermissions.required(~w(build)) == "content.edit"
  end
end

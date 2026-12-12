defmodule BezgelorWorld.StylistsSwitchTest do
  @moduledoc """
  Stylists ship off (`config :bezgelor_world, stylists_enabled: true` turns them on; the test config turns
  them on for the appearance tests). Off, a stylist is a vendor as before and a saved look is dropped.
  """
  use ExUnit.Case, async: false
  @moduletag :no_client_data

  alias BezgelorWorld.Handler.StylistHandler
  alias BezgelorWorld.Vendor

  @stylists [51_913, 51_914, 65_347, 65_351, 65_465, 71_501, 71_502]

  setup do
    before = Application.get_env(:bezgelor_world, :stylists_enabled)
    on_exit(fn -> Application.put_env(:bezgelor_world, :stylists_enabled, before) end)
  end

  test "the switch is off unless set to true" do
    Application.delete_env(:bezgelor_world, :stylists_enabled)
    refute Vendor.stylists_enabled?()
    Application.put_env(:bezgelor_world, :stylists_enabled, "yes")
    refute Vendor.stylists_enabled?()
    Application.put_env(:bezgelor_world, :stylists_enabled, true)
    assert Vendor.stylists_enabled?()
  end

  test "off, a stylist is offered as a vendor as before" do
    Application.put_env(:bezgelor_world, :stylists_enabled, false)

    for id <- @stylists, do: assert(Vendor.offered?(id), "stylist #{id} is not offered while stylists are off")
  end

  test "on, a stylist with only a guessed stock is not a vendor" do
    Application.put_env(:bezgelor_world, :stylists_enabled, true)

    for id <- @stylists, do: refute(Vendor.offered?(id), "stylist #{id} is offered while stylists are on")
  end

  test "off, a saved look is dropped without a reply" do
    Application.put_env(:bezgelor_world, :stylists_enabled, false)
    state = %{session_data: %{}}
    assert {:ok, ^state} = StylistHandler.handle(<<>>, state)
  end
end

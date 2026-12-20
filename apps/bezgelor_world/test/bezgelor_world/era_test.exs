defmodule BezgelorWorld.EraTest do
  @moduledoc """
  The pre-free-to-play era (`BezgelorWorld.Era`): the store, OmniBits from kills and login rewards
  came with Reloaded (patch notes 09/29/2015) and are off before it.
  """
  use BezgelorDb.DataCase, async: false

  alias BezgelorDb.DailyLogins
  alias BezgelorProtocol.Packets.World.ServerDailyLoginUpdate
  alias BezgelorWorld.Account.OmniBits
  alias BezgelorWorld.Era
  alias BezgelorWorld.Rewards.{DailyLogin, Login}
  alias BezgelorWorld.Storefront

  @runtime Path.expand("../../../../config/runtime.exs", __DIR__)

  setup do
    saved = Application.get_env(:bezgelor_world, :game_era)

    on_exit(fn ->
      if saved,
        do: Application.put_env(:bezgelor_world, :game_era, saved),
        else: Application.delete_env(:bezgelor_world, :game_era)
    end)

    {account, character} = account_with_character()
    {:ok, account: account, character: character}
  end

  test "the default is Reloaded; an unknown value counts as Reloaded" do
    Application.delete_env(:bezgelor_world, :game_era)
    assert Era.current() == :reloaded

    Application.put_env(:bezgelor_world, :game_era, :something)
    assert Era.current() == :reloaded

    Era.put(:pre_f2p)
    assert Era.pre_f2p?()
    refute Era.store?() or Era.omnibits?() or Era.login_rewards?()
  end

  test "before free-to-play the store sends no offer and refuses a purchase" do
    Era.put(:reloaded)
    %{offers: offers} = Storefront.catalog()
    offer = Enum.find(offers, & &1.active)
    assert offer, "the catalog has an active offer to compare with"

    Era.put(:pre_f2p)
    refute Enum.any?(Storefront.catalog().offers, & &1.active)
    refute Storefront.offer(offer.id).active
    assert Storefront.active_count() == 0
  end

  test "before free-to-play a kill drops no OmniBits", %{account: a} do
    Era.put(:pre_f2p)
    assert OmniBits.earn(a.id, 77, ~U[2026-12-03 12:00:00Z]) == []

    Era.put(:reloaded)
    assert [_grant, _notify, _weekly] = OmniBits.earn(a.id, 77, ~U[2026-12-03 12:00:00Z])
  end

  test "before free-to-play the login day is not counted and nothing is claimed", %{account: a, character: c} do
    Era.put(:pre_f2p)
    refute Enum.any?(Login.packets(c), &match?(%ServerDailyLoginUpdate{}, &1))
    assert DailyLogins.get(a.id) == nil

    # a day counted while the server played Reloaded stays waiting
    Era.put(:reloaded)
    DailyLogin.world_entry(a.id, c.id, ~D[2026-10-12])
    Era.put(:pre_f2p)
    assert DailyLogin.claim(%{account_id: a.id, character_id: c.id}) == {[], []}
    assert DailyLogin.available(DailyLogins.get(a.id)) == 1
  end

  describe "GAME_ERA" do
    setup do
      saved = System.get_env("GAME_ERA")
      on_exit(fn -> if saved, do: System.put_env("GAME_ERA", saved), else: System.delete_env("GAME_ERA") end)
      System.delete_env("GAME_ERA")
    end

    defp era_config do
      @runtime |> Config.Reader.read!(env: :dev, target: :host) |> get_in([:bezgelor_world, :game_era])
    end

    test "unset leaves config.exs alone; reloaded and pre_f2p set the era when the server starts" do
      assert era_config() == nil
      System.put_env("GAME_ERA", "pre_f2p")
      assert era_config() == :pre_f2p
      System.put_env("GAME_ERA", "reloaded")
      assert era_config() == :reloaded
    end

    test "a value that is not understood stops the start" do
      System.put_env("GAME_ERA", "classic")
      assert_raise RuntimeError, ~r/GAME_ERA is not reloaded or pre_f2p/, &era_config/0
    end
  end
end

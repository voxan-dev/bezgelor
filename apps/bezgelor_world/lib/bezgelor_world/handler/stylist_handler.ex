defmodule BezgelorWorld.Handler.StylistHandler do
  @moduledoc """
  ClientCharacterAppearanceChange (0x0144): the player saves a new look at a stylist
  (`BezgelorWorld.Appearance.Stylist`, which checks the player is at the stylist it last used
  from the session). Registered in `BezgelorWorld.HandlerRegistration`.
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.Packets.World.ClientCharacterAppearanceChange
  alias BezgelorWorld.Appearance.{Session, Stylist}

  @impl true
  def handle(payload, state) do
    # Stylists ship off (`config :bezgelor_world, stylists_enabled: true` turns them on): with the switch
    # off the save is dropped, as before this handler existed, and `Vendor.offered?/1` keeps a stylist a vendor.
    if BezgelorWorld.Vendor.stylists_enabled?() do
      Session.run(
        :client_character_appearance_change,
        ClientCharacterAppearanceChange,
        payload,
        state,
        &Stylist.change/2
      )
    else
      {:ok, state}
    end
  end
end

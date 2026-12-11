defmodule BezgelorWorld.EquipmentRefresh do
  @moduledoc """
  What a zone instance does when a player's equipment changes (NexusForever
  `Inventory.AddItem`/`RemoveItem` -> `ApplyProperties`/`RemoveProperties`
  and `Player.AddVisual`/`RemoveVisual`):

    * recompute the player's properties (base + equipped items) and default
      attack spell (which depends on the primary weapon) in its player info;
    * send ServerEntityVisualUpdate with the player's complete visual set to
      everyone in the zone, the player included (NexusForever emits it to the
      entity and every player who sees it on the next world update).

  NexusForever also emits ServerEntityPropertiesUpdate for the changed
  properties; that isn't sent yet because the player's entity is created with
  only BaseHealth (see docs/research/2026-10-10-inventory.md).
  """

  alias BezgelorProtocol.{Connection, PacketWriter}
  alias BezgelorProtocol.Packets.World.{ServerEntityCreate, ServerEntityVisualUpdate}
  alias BezgelorWorld.Spell.{DefaultAttack, PlayerProperties}

  require Logger

  @doc "Refresh player `guid` in a zone instance state; returns the new state."
  @spec refresh(map(), non_neg_integer()) :: map()
  def refresh(state, guid) do
    case Map.get(state.player_info, guid) do
      nil ->
        state

      info ->
        character = info.character
        BezgelorDb.WornCache.invalidate(Map.get(character, :id))
        equipped = PlayerProperties.equipped_items(character)

        info = %{
          info
          | properties: PlayerProperties.for_character(character, equipped),
            default_attack: DefaultAttack.spell4_id(character, equipped)
        }

        broadcast_visuals(state, guid, character)
        state = put_in(state.player_info[guid], info)
        sync_set_spells(state, guid, equipped)
    end
  end

  @doc """
  Put on player `guid` the spells its rune set bonuses grant and take off the
  ones they no longer do, as lasting passives (`{:spec_auras, ...}`); the
  granted list is kept in its player info (`:set_spells`). `equipped` is read
  from the database unless given.
  """
  @spec sync_set_spells(map(), non_neg_integer(), [map()] | nil) :: map()
  def sync_set_spells(state, guid, equipped \\ nil) do
    case Map.get(state.player_info, guid) do
      nil ->
        state

      # A dead player casts nothing: nothing is recorded, so the next change or entry grants it.
      %{ghost: %{}} ->
        state

      info ->
        worn =
          (equipped || PlayerProperties.equipped_items(info.character))
          |> Enum.reject(&BezgelorWorld.Durability.broken?/1)

        spells = BezgelorWorld.ItemProperties.set_spells(worn)
        had = Map.get(info, :set_spells, [])

        if spells != had, do: send(self(), {:spec_auras, guid, had -- spells, spells -- had})
        put_in(state.player_info[guid], Map.put(info, :set_spells, spells))
    end
  end

  @doc """
  Show a player's complete visuals to the zone again (a costume was saved, worn
  or taken off: what `BezgelorDb.WornCache` holds is dropped and read again).
  Returns the state unchanged.
  """
  @spec refresh_visuals(map(), non_neg_integer()) :: map()
  def refresh_visuals(state, guid) do
    case Map.get(state.player_info, guid) do
      nil ->
        state

      info ->
        BezgelorDb.WornCache.invalidate(Map.get(info.character, :id))
        tap(state, &broadcast_visuals(&1, guid, info.character))
    end
  end

  @doc "ServerEntityVisualUpdate for a player entity."
  @spec visual_update(non_neg_integer(), map()) :: ServerEntityVisualUpdate.t()
  def visual_update(guid, character) do
    %ServerEntityVisualUpdate{
      unit_id: guid,
      race: character.race || 0,
      sex: character.sex || 0,
      item_visuals: ServerEntityCreate.player_visuals(character, default_gear: false)
    }
  end

  defp broadcast_visuals(state, guid, character) do
    # (a DisguiseOutfit the player wears stays over the gear: Zone.OutfitAuras)
    update = visual_update(guid, character)
    update = %{update | item_visuals: BezgelorWorld.Zone.OutfitAuras.overlay(update.item_visuals, state.player_info[guid])}

    {:ok, writer} = ServerEntityVisualUpdate.write(update, PacketWriter.new())

    payload = PacketWriter.to_binary(writer)

    Enum.each(state.player_info, fn {_guid, other} ->
      Connection.send_packet(other.connection, :server_entity_visual_update, payload)
    end)
  rescue
    error ->
      Logger.warning("Could not send visual update for #{guid}: #{Exception.message(error)}")
  end
end

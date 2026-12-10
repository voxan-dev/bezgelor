defmodule BezgelorWorld.Handler.ItemMoveHandler do
  @moduledoc """
  ClientItemMove (0x0182), NexusForever `ClientItemMoveHandler`: the item at
  `From` must exist; `Inventory.CanMoveItem` failing sends ServerItemError
  with the item's guid, otherwise `Inventory.ItemMove`.

  A move into or out of the bank, or into a bank bag slot, also needs the bank
  open and the slot unlocked (`BezgelorWorld.Bank.Access.check/2`): otherwise
  ServerItemError, and the client puts the item back.

  Equipping an item also needs the character's game modes to allow it
  (`BezgelorWorld.GameModes.equip/2`, e.g. a mode that allows only common gear): otherwise
  ServerItemError (ItemNotValidForSlot) and the mode's line in chat.
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.PacketReader
  alias BezgelorProtocol.Packets.World.{ClientItemMove, ServerItemError}
  alias BezgelorWorld.Bank.Access
  alias BezgelorWorld.Handler.InventoryHandler
  alias BezgelorWorld.Inventory

  @impl true
  def handle(payload, state) do
    case ClientItemMove.read(PacketReader.new(payload)) do
      {:ok, %ClientItemMove{from: from, to: to}, _reader} ->
        gate = Access.check(state.session_data, [from, to])
        equip = equip_gate(state.session_data, from, to)
        InventoryHandler.run(state, "ClientItemMove", &move(&1, from, to, gate, equip))

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc false
  def move(model, from, to, gate \\ :ok, equip \\ fn _model, _item -> :ok end) do
    case Inventory.get_item(model, from.location, from.bag_index) do
      nil ->
        {:ignore, {:no_item, from}}

      item ->
        with :ok <- gate,
             :ok <- equip.(model, item),
             nil <- Inventory.can_move_item(model, item, to.location, to.bag_index) do
          {:ok, Inventory.move(model, item, {to.location, to.bag_index})}
        else
          {:error, error} -> {:error, %ServerItemError{item_guid: item.id, error_code: error}}
          error -> {:error, %ServerItemError{item_guid: item.id, error_code: error}}
        end
    end
  end

  # Inventory location 0 is the equipped items (`BezgelorWorld.Inventory`); bags in their
  # slots there are not gear.
  @equipped 0

  # The item that would end up equipped: the one moved onto an equipment slot, or, when an
  # equipped item is dragged onto an item in a bag, the bag item that takes its slot.
  defp equip_gate(session, from, to) do
    character = session[:character]

    fn model, item ->
      incoming =
        cond do
          to.location == @equipped -> item
          from.location == @equipped -> Inventory.get_item(model, to.location, to.bag_index)
          true -> nil
        end

      check_equip(character, incoming)
    end
  end

  defp check_equip(_character, nil), do: :ok

  defp check_equip(character, item) do
    if Map.get(item, :info, %{})[:bag?] == true do
      :ok
    else
      case BezgelorWorld.GameModes.equip(character, item.item_id) do
        :ok ->
          :ok

        {:deny, line} ->
          for {opcode, payload} <- BezgelorWorld.PlayerCommands.packets([line]),
              do: send(self(), {:send_packet, opcode, payload})

          :item_not_valid_for_slot
      end
    end
  end
end

defmodule BezgelorWorld.WorldPlugs do
  @moduledoc """
  The parts of an instanced map that are not in the map itself.

  A map can have sockets (`WorldSocket.tbl`): empty squares the server fills with a plug, a piece of another map
  (`World.tbl` type 4), by a ServerEntityCreate of type 15 that names the socket and the plug's world. Housing plots work
  this way (`Zone.HousingHooks`), and so does Maximum Security in Riot in the Void: without its plug the client has neither
  walls nor a floor there.

  An instance document lists its plugs under `plugs` (`socket`, `world`). They are sent with the map entry
  (`BezgelorWorld.Housing.Login`), so that the client has loaded them before the player can get there.
  """

  alias BezgelorCore.EntityId
  alias BezgelorData.Instances
  alias BezgelorProtocol.Packets.World.ServerEntityCreate

  # Unit ids of the plugs, clear of the housing plots' (0x0F00_0000).
  @guid_base 0x0F10_0000
  # What a housing plot's plug is sent with.
  @flags 63

  @doc "The plug entities of a world, as structs; `[]` for a world without any."
  @spec packets(non_neg_integer()) :: [struct()]
  def packets(world_id) do
    plugs = (Instances.for_world(world_id) || %{})["plugs"] || []

    for {%{"socket" => socket, "world" => world}, index} <- Enum.with_index(plugs) do
      %ServerEntityCreate{
        guid: EntityId.build(:object, @guid_base + index),
        entity_type: ServerEntityCreate.plug_type(),
        socket_id: socket,
        plug_id: world,
        plug_flags: @flags,
        faction1: 0,
        faction2: 0
      }
    end
  end
end

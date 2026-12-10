defmodule BezgelorWorld.Zone.TradeHooks do
  @moduledoc """
  What a player-to-player trade (`BezgelorWorld.Trade.Server`) asks of a zone
  instance: how the traders are doing. The zone answers one call,
  `Instance.trade_probe/2`, from its own state; the trade process decides what
  to do with the answer (range, death, combat, a trader who left the zone).
  """

  alias BezgelorCore.Entity

  @doc """
  The traders' state: `guid => %{character_id, name, faction, level, position,
  alive?, in_combat?, connection, game_modes}`. A guid that isn't a player here is absent.
  """
  @spec probe(map(), [non_neg_integer()]) :: %{non_neg_integer() => map()}
  def probe(state, guids) do
    for guid <- guids, info = state.player_info[guid], info != nil, into: %{} do
      entity = state.entities[guid] || %Entity{}
      character = info.character

      {guid,
       %{
         character_id: Map.get(character, :id),
         name: Map.get(character, :name) || "Unknown",
         faction: Map.get(character, :faction_id),
         level: Map.get(character, :level),
         game_modes: Map.get(character, :game_modes) || [],
         position: entity.position,
         alive?: info[:ghost] == nil and (entity.health || 0) > 0,
         in_combat?: MapSet.member?(Map.get(state, :players_in_combat, MapSet.new()), guid),
         connection: info[:connection]
       }}
    end
  end
end

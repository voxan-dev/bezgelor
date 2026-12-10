defmodule BezgelorWorld.GameModes.HardcoreRewardsTest do
  @moduledoc """
  Hardcore's level rewards in `config/game_modes.exs`: one item every ten levels, and every
  item is a row of the client's Item2 table (a mistyped id would send an empty mail).
  Needs the extracted client tables.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.GameModes

  defp hardcore, do: Enum.find(GameModes.all(), &(&1.id == :hardcore))

  test "a reward every ten levels" do
    assert hardcore().rewards |> Map.keys() |> Enum.sort() == [10, 20, 30, 40, 50]
  end

  test "every reward item exists in the client's item table" do
    for {level, rewards} <- hardcore().rewards,
        {:items, items} <- rewards,
        {item_id, count} <- items do
      assert count >= 1
      assert {:ok, _} = BezgelorData.get_item(item_id),
             "level #{level}: item #{item_id} not found"
    end
  end
end

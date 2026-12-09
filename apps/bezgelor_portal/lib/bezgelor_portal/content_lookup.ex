defmodule BezgelorPortal.ContentLookup do
  @moduledoc """
  Names for the content editor: find a creature by name or id, name a creature or a world. The
  names come from the extracted client text (`BezgelorData.Names`); without it a creature is
  found by its id alone.
  """

  alias BezgelorData.Names

  @doc """
  Creatures whose name contains `query` (case ignored), or the creature of that id, at most
  `limit`: `[%{id, name}]`, exact and shorter names first.
  """
  @spec find_creatures(String.t(), pos_integer()) :: [%{id: non_neg_integer(), name: String.t()}]
  def find_creatures(query, limit \\ 20) do
    query = String.trim(query || "")

    cond do
      query == "" ->
        []

      match?({_, ""}, Integer.parse(query)) ->
        {id, ""} = Integer.parse(query)

        case BezgelorData.get_creature(id) do
          {:ok, _} -> [%{id: id, name: creature_name(id)}]
          :error -> []
        end

      String.length(query) < 3 ->
        []

      true ->
        needle = String.downcase(query)

        index()
        |> Enum.filter(fn {_id, _name, down} -> String.contains?(down, needle) end)
        |> Enum.sort_by(fn {id, name, down} -> {down != needle, String.length(name), id} end)
        |> Enum.take(limit)
        |> Enum.map(fn {id, name, _} -> %{id: id, name: name} end)
    end
  end

  @doc "A creature's name, or `creature <id>`."
  @spec creature_name(non_neg_integer() | nil) :: String.t()
  def creature_name(id), do: Names.name(:creature, id)

  @doc "A world's name, or `world <id>`."
  @spec world_name(non_neg_integer() | nil) :: String.t()
  def world_name(id), do: Names.name(:world, id)

  # {id, name, downcased name} of every named creature, built once.
  defp index do
    case :persistent_term.get({__MODULE__, :index}, nil) do
      nil ->
        index =
          for c <- BezgelorData.list_creatures(),
              id = c[:id],
              is_integer(id),
              name = Names.name(:creature, id),
              not String.starts_with?(name, "creature "),
              do: {id, name, String.downcase(name)}

        :persistent_term.put({__MODULE__, :index}, index)
        index

      index ->
        index
    end
  end
end

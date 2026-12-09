defmodule BezgelorData.CustomSpawns do
  @moduledoc """
  The server's own spawns and moves: what the server's operator placed by hand in the portal's
  content editor (`BezgelorPortalWeb.Admin.ContentSpawnsLive`), kept apart from the project's data.

  The file is `priv/custom/spawns.json` of this app (`path/0`; `config :bezgelor_data, :custom_dir`
  moves the directory). It is not under `priv/data`, so the provenance registry and the generators
  never touch it, and an operator's fork can take the project's data updates without merge
  conflicts in it. A missing file is an empty one.

  The document has two lists:

    * `spawns`: units added to a world, in the entry shape of `designed_scenery.json` plus an `id`
      (`world_id`, `creature_id`, `entity_type`, `position`, `rotation`, `level`, `faction1`,
      `faction2`, `respawn_time_ms`, `provenance`, `basis`). `BezgelorWorld.DesignedSpawns` spawns
      them with the designed spawns.
    * `moves`: edits of units the world already has (captured or designed), in the entry shape of
      `designed_spawn_moves.json` plus an `id`: the unit is named by `world_id`, `creature_id` and
      `from` (where it stands), and the edit sets any of `to` (a new position), `rotation`,
      `level`, `faction1`, `faction2`, `respawn_time_ms` and `display_info`, or `retire` (take it
      out), with `provenance` and `basis`.

  Every entry says how sure it is (`provenance`: reference, derived or guess) and why (`basis`),
  as the project's own data does (docs/design/provenance.md). `write/1` refuses a document with an
  invalid entry, and writes the file in the project's JSON layout (one-space indent, fields in a
  fixed order) so a commit's diff shows only what changed.
  """

  @file_name "spawns.json"
  @classes ~w(reference derived guess)
  @default_entity_type 10

  @spawn_fields ~w(id world_id creature_id entity_type position rotation level faction1 faction2 respawn_time_ms provenance basis)
  @move_fields ~w(id world_id creature_id from to retire rotation level faction1 faction2 respawn_time_ms display_info provenance basis)
  @edit_fields ~w(to retire rotation level faction1 faction2 respawn_time_ms display_info)

  @type entry :: %{String.t() => term()}
  @type doc :: %{String.t() => [entry()]}

  @doc "The directory of the server's own data."
  @spec dir() :: String.t()
  def dir do
    Application.get_env(:bezgelor_data, :custom_dir) ||
      Path.join(:code.priv_dir(:bezgelor_data), "custom")
  end

  @doc "The file the content editor writes."
  @spec path() :: String.t()
  def path, do: Path.join(dir(), @file_name)

  @doc "The valid provenance values."
  @spec classes() :: [String.t()]
  def classes, do: @classes

  @doc "A document with no spawns and no moves."
  @spec empty() :: doc()
  def empty, do: %{"spawns" => [], "moves" => []}

  @doc """
  The document, `{:ok, doc}` (an empty one when the file is missing), or `{:error, reason}` when
  the file cannot be read or is not JSON.
  """
  @spec read() :: {:ok, doc()} | {:error, term()}
  def read do
    case File.read(path()) do
      {:ok, body} ->
        case Jason.decode(body) do
          {:ok, %{} = json} ->
            {:ok, %{"spawns" => list(json["spawns"]), "moves" => list(json["moves"])}}

          {:ok, _} ->
            {:error, :not_an_object}

          {:error, error} ->
            {:error, error}
        end

      {:error, :enoent} ->
        {:ok, empty()}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp list(l) when is_list(l), do: Enum.filter(l, &is_map/1)
  defp list(_), do: []

  @doc """
  Write `doc` to `path/0` (through a temporary file, so a reader never sees half of it).
  `{:error, problems}` (a list of strings) and nothing written when an entry is invalid.
  """
  @spec write(doc()) :: :ok | {:error, [String.t()] | term()}
  def write(doc) do
    case problems(doc) do
      [] ->
        target = path()
        tmp = target <> ".tmp"

        with :ok <- File.mkdir_p(Path.dirname(target)),
             :ok <- File.write(tmp, encode(doc)) do
          File.rename(tmp, target)
        end

      problems ->
        {:error, problems}
    end
  end

  @doc "`doc` as the file's text."
  @spec encode(doc()) :: String.t()
  def encode(doc) do
    ordered =
      Jason.OrderedObject.new([
        {"_comment",
         "The server's own spawns and moves, written by the portal's content editor " <>
           "(BezgelorData.CustomSpawns). Every entry has a provenance and a basis."},
        {"spawns", Enum.map(doc["spawns"] || [], &ordered(&1, @spawn_fields))},
        {"moves", Enum.map(doc["moves"] || [], &ordered(&1, @move_fields))}
      ])

    Jason.encode!(ordered, pretty: [indent: " "]) <> "\n"
  end

  defp ordered(entry, fields) do
    known = for f <- fields, Map.has_key?(entry, f), not is_nil(entry[f]), do: {f, entry[f]}
    extra = for {k, v} <- Enum.sort(entry), k not in fields, not is_nil(v), do: {k, v}
    Jason.OrderedObject.new(known ++ extra)
  end

  @doc "Everything wrong with `doc`'s entries; `[]` when it can be written."
  @spec problems(doc()) :: [String.t()]
  def problems(doc) do
    spawns = doc["spawns"] || []
    moves = doc["moves"] || []

    ids = Enum.map(spawns ++ moves, & &1["id"])

    duplicates =
      for {id, n} <- Enum.frequencies(ids), n > 1, do: "id #{inspect(id)} is used #{n} times"

    duplicates ++
      Enum.flat_map(spawns, &spawn_problems/1) ++ Enum.flat_map(moves, &move_problems/1)
  end

  @doc "Everything wrong with one spawn entry."
  @spec spawn_problems(entry()) :: [String.t()]
  def spawn_problems(e) do
    label = "spawn #{e["id"] || "(no id)"}"

    [
      id_problem(e),
      positive_int(e, "world_id"),
      positive_int(e, "creature_id"),
      optional(e, "entity_type", &non_neg_int?/1, "a whole number"),
      vector(e, "position"),
      optional(e, "rotation", &vector?/1, "three numbers"),
      optional(e, "level", &(is_integer(&1) and &1 in 1..60), "a level from 1 to 60"),
      optional(e, "faction1", &non_neg_int?/1, "a faction id"),
      optional(e, "faction2", &non_neg_int?/1, "a faction id"),
      optional(e, "respawn_time_ms", &non_neg_int?/1, "milliseconds (0: never)")
      | provenance_problems(e)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&"#{label}: #{&1}")
  end

  @doc "Everything wrong with one move entry."
  @spec move_problems(entry()) :: [String.t()]
  def move_problems(e) do
    label = "move #{e["id"] || "(no id)"}"

    [
      id_problem(e),
      positive_int(e, "world_id"),
      positive_int(e, "creature_id"),
      vector(e, "from"),
      optional(e, "to", &vector?/1, "three numbers"),
      optional(e, "retire", &is_boolean/1, "true or false"),
      optional(e, "rotation", &vector?/1, "three numbers"),
      optional(e, "level", &(is_integer(&1) and &1 in 1..60), "a level from 1 to 60"),
      optional(e, "faction1", &non_neg_int?/1, "a faction id"),
      optional(e, "faction2", &non_neg_int?/1, "a faction id"),
      optional(e, "respawn_time_ms", &non_neg_int?/1, "milliseconds (0: never)"),
      optional(e, "display_info", &non_neg_int?/1, "a Creature2DisplayInfo id"),
      if(Enum.all?(@edit_fields, &(e[&1] in [nil, false])),
        do: "changes nothing (set a new position, a value, or retire)"
      )
      | provenance_problems(e)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&"#{label}: #{&1}")
  end

  defp id_problem(%{"id" => id}) when is_binary(id) and id != "", do: nil
  defp id_problem(_), do: "has no id"

  defp positive_int(e, key) do
    case e[key] do
      n when is_integer(n) and n > 0 -> nil
      _ -> "#{key} must be a positive whole number"
    end
  end

  defp vector(e, key), do: if(vector?(e[key]), do: nil, else: "#{key} must be three numbers")

  defp optional(e, key, valid?, what) do
    case e[key] do
      nil -> nil
      v -> if valid?.(v), do: nil, else: "#{key} must be #{what}"
    end
  end

  defp provenance_problems(e) do
    [
      if(e["provenance"] in @classes,
        do: nil,
        else: "provenance must be one of #{Enum.join(@classes, ", ")}"
      ),
      if(is_binary(e["basis"]) and String.trim(e["basis"]) != "",
        do: nil,
        else: "needs a basis (why it is here)"
      )
    ]
  end

  defp vector?([x, y, z]) when is_number(x) and is_number(y) and is_number(z), do: true
  defp vector?(_), do: false

  defp non_neg_int?(n), do: is_integer(n) and n >= 0

  @doc "A new entry id, unique within `doc` (`s-1a2b3c4d` for a spawn, `m-...` for a move)."
  @spec new_id(doc(), :spawn | :move) :: String.t()
  def new_id(doc, kind) do
    prefix = if kind == :spawn, do: "s-", else: "m-"
    taken = MapSet.new((doc["spawns"] || []) ++ (doc["moves"] || []), & &1["id"])
    id = prefix <> Base.encode16(:crypto.strong_rand_bytes(4), case: :lower)
    if MapSet.member?(taken, id), do: new_id(doc, kind), else: id
  end

  @doc "The entity type a spawn entry gets when it names none (NonPlayer)."
  @spec default_entity_type() :: non_neg_integer()
  def default_entity_type, do: @default_entity_type

  @doc "`doc` with `entry` in `list` (\"spawns\" or \"moves\"): replacing the entry of its id, or added."
  @spec put(doc(), String.t(), entry()) :: doc()
  def put(doc, list, %{"id" => id} = entry) when list in ["spawns", "moves"] do
    entries = doc[list] || []

    entries =
      if Enum.any?(entries, &(&1["id"] == id)),
        do: Enum.map(entries, &if(&1["id"] == id, do: entry, else: &1)),
        else: entries ++ [entry]

    Map.put(doc, list, entries)
  end

  @doc "`doc` without the entry `id`."
  @spec delete(doc(), String.t()) :: doc()
  def delete(doc, id) do
    doc
    |> Map.update("spawns", [], fn l -> Enum.reject(l, &(&1["id"] == id)) end)
    |> Map.update("moves", [], fn l -> Enum.reject(l, &(&1["id"] == id)) end)
  end

  @doc "A position rounded to the millimetre, as the file stores it."
  @spec round_vector([number()] | {number(), number(), number()}) :: [float()]
  def round_vector({x, y, z}), do: round_vector([x, y, z])
  def round_vector(v) when is_list(v), do: Enum.map(v, &Float.round(&1 * 1.0, 3))
end

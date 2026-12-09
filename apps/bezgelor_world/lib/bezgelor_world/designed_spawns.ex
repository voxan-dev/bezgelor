defmodule BezgelorWorld.DesignedSpawns do
  @moduledoc """
  Spawns for quest creatures the NexusForever world data (retail captures)
  doesn't have: quest NPCs that were phased, objects a script spawned, monsters
  a capture missed (#102). `tools/designed_spawns/generate.py` places them from
  the client's own tables (the quest's receiver location, the objective's map
  markers) into `apps/bezgelor_data/priv/data/designed_spawns.json`; every
  entry has a `label` saying where its position comes from, and the whole set
  is a designed value (docs/design/designed-values.md, "Designed spawns").

  `for_world/1` returns a world's entries as spawn definitions in the shape of
  `creature_spawns.json` (`BezgelorWorld.Zone.Creatures` spawns them with the
  captured ones), flagged `designed: true`, as the entity type of the entry
  (Creature2 CreationTypeEnum, see the generator). Missing file: no designed spawns.
  """

  require Logger

  @file_name "designed_spawns.json"
  @scenery_file "designed_scenery.json"

  @doc "Spawn definitions of the designed spawns in `world_id`."
  @spec for_world(non_neg_integer()) :: [map()]
  def for_world(world_id), do: Map.get(all(), world_id, [])

  @doc "Every world's designed spawns: `%{world_id => [spawn_def]}`."
  @spec all() :: %{non_neg_integer() => [map()]}
  def all do
    case :persistent_term.get({__MODULE__, :all}, nil) do
      nil ->
        spawns = load()
        :persistent_term.put({__MODULE__, :all}, spawns)
        spawns

      spawns ->
        spawns
    end
  end

  @doc """
  Spawn definitions of the server's own spawns in `world_id` (`BezgelorData.CustomSpawns`, the
  portal's content editor), flagged `designed: true` and `custom_id:` (the entry's id), with
  `custom_rev:` (a hash of the entry) so a running zone can tell a changed entry from a kept one
  (`BezgelorWorld.Zone.Creatures.sync_custom/2`). An entry without a level gets the creature's own.
  """
  @spec custom_for_world(non_neg_integer()) :: [map()]
  def custom_for_world(world_id), do: Map.get(custom(), world_id, [])

  @doc "Every world's own spawns: `%{world_id => [spawn_def]}`."
  @spec custom() :: %{non_neg_integer() => [map()]}
  def custom do
    case :persistent_term.get({__MODULE__, :custom}, nil) do
      nil ->
        {spawns, moves} = load_custom()
        :persistent_term.put({__MODULE__, :custom}, spawns)
        :persistent_term.put({__MODULE__, :custom_moves}, moves)
        spawns

      spawns ->
        spawns
    end
  end

  defp custom_moves do
    case :persistent_term.get({__MODULE__, :custom_moves}, nil) do
      nil ->
        custom()
        :persistent_term.get({__MODULE__, :custom_moves}, %{})

      moves ->
        moves
    end
  end

  @doc """
  Forget the cached spawns and moves, so the next read takes the files as they are now (the
  content editor calls it after a save). Zones already running keep their units until
  `BezgelorWorld.Portal.apply_custom_spawns/1` brings them in line.
  """
  @spec reload() :: :ok
  def reload do
    for key <- [:all, :moves, :custom, :custom_moves], do: :persistent_term.erase({__MODULE__, key})
    :ok
  end

  @doc false
  def parse_custom(%{"spawns" => spawns, "moves" => moves}) do
    spawns =
      spawns
      |> Enum.map(fn e ->
        e
        |> Map.put_new("entity_type", BezgelorData.CustomSpawns.default_entity_type())
        |> spawn_def()
        |> Map.merge(%{
          custom_id: e["id"],
          custom_rev: :erlang.phash2(e),
          stand_in: false,
          stat_overrides: if(is_integer(e["level"]), do: [%{stat_id: 10, value: e["level"] * 1.0}], else: [])
        })
      end)
      |> Enum.group_by(& &1.world_id)

    {spawns, parse_moves(%{"moves" => moves})}
  end

  defp load_custom do
    case BezgelorData.CustomSpawns.read() do
      {:ok, doc} ->
        {spawns, moves} = parse_custom(doc)
        n = Enum.sum(for {_, l} <- spawns, do: length(l))
        if n > 0, do: Logger.info("[Spawns] #{n} own spawns (#{BezgelorData.CustomSpawns.path()})")
        {spawns, moves}

      {:error, error} ->
        Logger.warning("[Spawns] Own spawns not read (#{BezgelorData.CustomSpawns.path()}): #{inspect(error)}")
        {%{}, %{}}
    end
  end

  @doc "The creature ids of a world's designed spawns."
  @spec creature_ids(non_neg_integer()) :: MapSet.t(non_neg_integer())
  def creature_ids(world_id), do: for(s <- for_world(world_id), into: MapSet.new(), do: s.creature_id)

  @doc false
  def parse(%{"spawns" => spawns}) do
    spawns
    |> Enum.map(&spawn_def/1)
    |> Enum.group_by(& &1.world_id)
  end

  def parse(_), do: %{}

  defp spawn_def(e) do
    %{
      world_id: e["world_id"],
      entity_type: entity_type(e["entity_type"]),
      creature_id: e["creature_id"],
      # None unless the entry gives one: the zone numbers a checklist objective's units
      # (`BezgelorWorld.Quest.ChecklistIndex`); a client reads none as 0.
      quest_checklist_idx: e["quest_checklist_idx"],
      position: Enum.map(e["position"], &(&1 * 1.0)),
      rotation: Enum.map(e["rotation"] || [0.0, 0.0, 0.0], &(&1 * 1.0)),
      area_id: e["area_id"] || 0,
      display_info: e["display_info"] || 0,
      outfit_info: 0,
      faction1: e["faction1"],
      faction2: e["faction2"],
      respawn_time_ms: e["respawn_time_ms"] || 0,
      patrol_path_id: nil,
      stat_overrides: [%{stat_id: 10, value: (e["level"] || 1) * 1.0}],
      designed: true,
      quest_id: e["quest_id"],
      label: e["basis"],
      # A kill target placed by a guess (its objective has no marker: beside the quest giver, or
      # in this world in place of one the world data lacks) holds its fire until it is hit
      # (`Zone.CreatureCombat.holds_fire?/1`): such a spot is often where players gather. An
      # entry says `"stand_in": false` when its guessed spot is the enemy's own ground.
      stand_in: e["role"] == "kill" and e["provenance"] == "guess" and e["stand_in"] != false
    }
    |> put_active_prop(e["active_prop_id"])
  end

  # An entry may stand on a world prop of the client's map (`active_prop_id`, the prop's id): the
  # client draws the unit in place of that prop (`BezgelorWorld.PropBindings`), so a prop the
  # capture has no unit for becomes a unit a player can select.
  defp put_active_prop(spawn_def, id) when is_integer(id) and id > 0,
    do: Map.put(spawn_def, :active_prop_id, id)

  defp put_active_prop(spawn_def, _id), do: spawn_def

  # The generator gives each entry the entity type its Creature2 CreationTypeEnum names, as
  # the captures carry it (a Simple quest object such as 5960's Skeech Burrow 26640 is not a
  # NonPlayer combatant); only the unit kinds the creature pipeline spawns, else NonPlayer.
  # An InstancePortal (14) is the one other kind: the way into an instanced map, as the captured
  # object spawns of a portal carry it (a training room's entrance teleporter, `role` "entrance").
  @instance_portal 14

  defp entity_type(type) do
    if type in BezgelorProtocol.Packets.World.ServerEntityCreate.unit_model_types() or type == @instance_portal,
      do: type,
      else: 0
  end

  @moves_file "designed_spawn_moves.json"
  # A move names its captured spawn by creature and position, within this distance (metres).
  @move_near 0.05

  @doc """
  `defs` (a world's spawn definitions) with the designed moves of `world_id` applied
  (`designed_spawn_moves.json`): a captured unit no player can reach where the capture put it,
  because what it stood on is not in the world data, stands where the player can use it. The
  Ship Controls of "Last Resistance" (39962) stood 6 m above the dock, on a transport ship the
  world data lacks (bez-in1x). A move marked `"retire": true` takes the captured unit out of the
  world instead (a duplicate the capture holds twice, Camp Icefury's second ship controls).
  Missing file: no moves.
  """
  @spec apply_moves([map()], non_neg_integer(), %{non_neg_integer() => [map()]}) :: [map()]
  def apply_moves(defs, world_id, all \\ moves()) do
    case Map.get(all, world_id, []) do
      [] ->
        defs

      moves ->
        defs
        |> Enum.map(&move(&1, moves))
        |> Enum.reject(&(&1 == :retired))
    end
  end

  defp move(%{creature_id: id, position: [_, _, _] = position} = spawn_def, moves) do
    case Enum.find(moves, &(&1.creature_id == id and near_enough?(&1.from, position))) do
      nil -> spawn_def
      %{retire: true} -> :retired
      m -> spawn_def |> Map.put(:position, m.to) |> apply_overrides(m.overrides) |> mark_edit(m, position)
    end
  end

  defp move(spawn_def, _moves), do: spawn_def

  # A unit an edit of the server's own changed remembers which edit (and its revision) and where
  # the unit stood before, so a running zone can undo or redo the edit (`Zone.Creatures.sync_edits/2`).
  defp mark_edit(spawn_def, %{custom_id: nil}, _from), do: spawn_def

  defp mark_edit(spawn_def, m, from),
    do: Map.merge(spawn_def, %{custom_edit: m.custom_id, custom_edit_rev: m.custom_rev, custom_from: from})

  @doc false
  def near?(a, b), do: near_enough?(a, b)

  defp near_enough?(a, b) do
    d = a |> Enum.zip(b) |> Enum.map(fn {x, y} -> (x - y) * (x - y) end) |> Enum.sum()
    :math.sqrt(d) <= @move_near
  end

  @doc """
  Every world's designed moves: `%{world_id => [%{creature_id, from, to}]}`, the project's
  (`designed_spawn_moves.json`) and the server's own (`BezgelorData.CustomSpawns`).
  """
  @spec moves() :: %{non_neg_integer() => [map()]}
  def moves do
    case :persistent_term.get({__MODULE__, :moves}, nil) do
      nil ->
        moves = Map.merge(load_moves(), custom_moves(), fn _world, a, b -> a ++ b end)
        :persistent_term.put({__MODULE__, :moves}, moves)
        moves

      moves ->
        moves
    end
  end

  @doc false
  def parse_moves(%{"moves" => moves}) when is_list(moves) do
    moves
    |> Enum.map(fn m ->
      %{
        world_id: m["world_id"],
        creature_id: m["creature_id"],
        from: Enum.map(m["from"], &(&1 * 1.0)),
        to: Enum.map(m["to"] || m["from"], &(&1 * 1.0)),
        retire: m["retire"] == true,
        overrides: overrides(m),
        custom_id: m["id"],
        custom_rev: :erlang.phash2(m)
      }
    end)
    |> Enum.group_by(& &1.world_id)
  end

  def parse_moves(_), do: %{}

  # What an edit of the server's own (`BezgelorData.CustomSpawns`) changes besides the position.
  defp overrides(m) do
    level = m["level"]

    [
      rotation: m["rotation"] && Enum.map(m["rotation"], &(&1 * 1.0)),
      faction1: m["faction1"],
      faction2: m["faction2"],
      respawn_time_ms: m["respawn_time_ms"],
      display_info: m["display_info"],
      stat_overrides: is_integer(level) && level
    ]
    |> Enum.reject(fn {_k, v} -> v in [nil, false] end)
    |> Map.new()
  end

  defp apply_overrides(spawn_def, overrides) do
    Enum.reduce(overrides, spawn_def, fn
      {:stat_overrides, level}, d ->
        stats = Enum.reject(d[:stat_overrides] || [], &match?(%{stat_id: 10}, &1))
        Map.put(d, :stat_overrides, [%{stat_id: 10, value: level * 1.0} | stats])

      {key, value}, d ->
        Map.put(d, key, value)
    end)
  end

  @doc """
  The server's own edits of `world_id`'s units (moves with an id, `BezgelorData.CustomSpawns`):
  `[%{custom_id, custom_rev, creature_id, from, retire}]`. A running zone brings its units in line
  with them (`BezgelorWorld.Zone.Creatures.sync_edits/2`).
  """
  @spec custom_edits(non_neg_integer()) :: [map()]
  def custom_edits(world_id),
    do: for(m <- Map.get(custom_moves(), world_id, []), m.custom_id != nil, do: m)

  defp load_moves do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @moves_file)

    with {:ok, body} <- File.read(path),
         {:ok, json} <- Jason.decode(body) do
      parse_moves(json)
    else
      _ -> %{}
    end
  end

  defp load do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @file_name)

    with {:ok, body} <- File.read(path),
         {:ok, json} <- Jason.decode(body) do
      spawns = Map.merge(parse(json), load_scenery(), fn _world, a, b -> a ++ b end)
      Logger.info("[Spawns] #{Enum.sum(for {_, l} <- spawns, do: length(l))} designed spawns")
      spawns
    else
      error ->
        Logger.warning("[Spawns] No designed spawns (#{path}): #{inspect(error)}")
        %{}
    end
  end

  # `designed_scenery.json`: units the client's world shows that neither the captures nor the
  # generator have, written by hand (the Dominion ships of Camp Icefury), in the generator's
  # entry shape. A separate file, so regenerating `designed_spawns.json` cannot drop them.
  # Missing file: none.
  defp load_scenery do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @scenery_file)

    with {:ok, body} <- File.read(path),
         {:ok, json} <- Jason.decode(body) do
      parse(json)
    else
      _ -> %{}
    end
  end
end

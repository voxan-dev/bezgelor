defmodule BezgelorWorld.Builder do
  @moduledoc """
  Placing and moving NPCs and objects from inside the game: the server end of the Field Kit's
  builder window (`addons/BezgelorFieldKit/Builder.lua`) and of `/c build`.

  Every change is an entry of the server's own spawns and moves (`BezgelorData.CustomSpawns`,
  `priv/custom/spawns.json`), the file the portal's content editor and the desktop editor
  (`tools/client_patch/gui.py`) write too, and is applied to the running zones of the world at once
  (`BezgelorWorld.Portal.apply_custom_spawns/1`):

    * a unit the world already has (captured or designed) is changed by a move entry, named by
      its creature and the position it stands at in the world data (`from`);
    * a unit placed here is a spawn entry, changed in place.

  A unit is named by a `ref`: `%{"spawn" => id}` for a spawn entry, `%{"creature_id" => id,
  "from" => [x, y, z]}` for any other unit.

  Directions follow the player: forward is the way the player faces, (-sin yaw, -cos yaw) in
  x/z as elsewhere in the server (`BezgelorWorld.TeleportShortcuts`). Turning changes the yaw;
  pitch and roll are the rotation's second and third numbers.

  Undo: each change returns the document as it was before (`{:ok, unit, before}`); the caller
  keeps those (the connection's session) and `restore/2` writes one back.
  """

  alias BezgelorData.CustomSpawns
  alias BezgelorWorld.Zone.Creatures

  @max_radius 200.0
  @max_step 50.0
  @max_angle 180.0
  @default_basis "Placed or changed in game with the builder"
  @hows ~w(forward back left right up down yaw_left yaw_right pitch_up pitch_down roll_left roll_right)

  @type ref :: map()
  @type unit :: map()

  @doc "The ways `nudge/6` moves or turns a unit."
  @spec hows() :: [String.t()]
  def hows, do: @hows

  @doc "The largest scan radius, step and angle a request may ask for."
  @spec limits() :: map()
  def limits, do: %{radius: @max_radius, step: @max_step, angle: @max_angle}

  # -- reading -------------------------------------------------------------------------------

  @doc """
  The units of `world_id` within `radius` metres of `position`, nearest first, as the zone spawns
  them (captured, designed and own, with the own edits applied), at most `limit`:
  `%{ref, creature_id, name, entity_type, position, rotation, distance, state}` (`state`: "own",
  "moved", "changed" or "").
  """
  @spec scan(non_neg_integer(), {number(), number(), number()}, number(), pos_integer()) :: [
          unit()
        ]
  def scan(world_id, {x, y, z}, radius, limit \\ 60) do
    radius = min(radius * 1.0, @max_radius)

    case Creatures.world_spawn_defs(world_id) do
      {:ok, defs, _designed} ->
        for %{position: [sx, sy, sz]} = d <- defs,
            distance = :math.sqrt((sx - x) ** 2 + (sy - y) ** 2 + (sz - z) ** 2),
            distance <= radius do
          d |> unit() |> Map.put(:distance, Float.round(distance, 1))
        end
        |> Enum.sort_by(& &1.distance)
        |> Enum.take(limit)

      :error ->
        []
    end
  end

  @doc "The unit `ref` names in `world_id` as the zone spawns it now, or nil."
  @spec find(non_neg_integer(), ref()) :: unit() | nil
  def find(world_id, ref) do
    case Creatures.world_spawn_defs(world_id) do
      {:ok, defs, _designed} ->
        defs |> Enum.find(&matches?(&1, ref)) |> then(&(&1 && unit(&1)))

      :error ->
        nil
    end
  end

  defp matches?(d, %{"spawn" => id}), do: d[:custom_id] == id

  defp matches?(d, %{"creature_id" => cid, "from" => from}) do
    d[:custom_id] == nil and d.creature_id == cid and match?([_, _, _], d[:position]) and
      BezgelorWorld.DesignedSpawns.near?(d[:custom_from] || d.position, from)
  end

  defp matches?(_d, _ref), do: false

  defp unit(d) do
    ref =
      if d[:custom_id],
        do: %{"spawn" => d.custom_id},
        else: %{"creature_id" => d.creature_id, "from" => round3(d[:custom_from] || d.position)}

    %{
      ref: ref,
      creature_id: d.creature_id,
      name: BezgelorData.Names.name(:creature, d.creature_id),
      entity_type: d[:entity_type] || 0,
      position: round3(d.position),
      rotation: round3(d[:rotation] || [0.0, 0.0, 0.0]),
      state:
        cond do
          d[:custom_id] -> "own"
          d[:custom_edit] && d[:custom_from] && d.position != d.custom_from -> "moved"
          d[:custom_edit] -> "changed"
          true -> ""
        end
    }
  end

  @doc """
  Creatures whose name contains `query` (or the creature of that id), at most `limit`:
  `[%{id, name, entity_type}]`. `kind`: :all, :npc (NonPlayer) or :object (anything else).
  """
  @spec search(String.t(), :all | :npc | :object, pos_integer()) :: [map()]
  def search(query, kind \\ :all, limit \\ 40) do
    query = String.trim(query || "")

    found =
      case Integer.parse(query) do
        {id, ""} ->
          case BezgelorData.get_creature(id) do
            {:ok, c} -> [entry(id, c)]
            :error -> []
          end

        _ when byte_size(query) < 3 ->
          []

        _ ->
          needle = String.downcase(query)

          for c <- BezgelorData.list_creatures(),
              id = c[:id],
              is_integer(id),
              e = entry(id, c),
              String.contains?(String.downcase(e.name), needle),
              do: e
      end

    found
    |> Enum.filter(fn e ->
      case kind do
        :npc -> e.entity_type == 0
        :object -> e.entity_type != 0
        _ -> true
      end
    end)
    |> Enum.sort_by(
      &{String.downcase(&1.name) != String.downcase(query), String.length(&1.name), &1.id}
    )
    |> Enum.take(limit)
  end

  defp entry(id, c),
    do: %{
      id: id,
      name: BezgelorData.Names.name(:creature, id),
      entity_type: Map.get(c, :creation_type, 0) || 0
    }

  # -- changing ------------------------------------------------------------------------------

  @doc """
  Place creature `creature_id` at `position`, facing `yaw`: a new spawn entry, at once in the
  world. `{:ok, unit, before}` or `{:error, reason}`.
  """
  @spec place(
          non_neg_integer(),
          pos_integer(),
          {number(), number(), number()},
          number(),
          String.t() | nil
        ) ::
          {:ok, unit(), map()} | {:error, term()}
  def place(world_id, creature_id, {x, y, z}, yaw, basis \\ nil) do
    case BezgelorData.get_creature(creature_id) do
      {:ok, c} ->
        change(world_id, fn doc ->
          id = CustomSpawns.new_id(doc, :spawn)

          entry = %{
            "id" => id,
            "world_id" => world_id,
            "creature_id" => creature_id,
            "entity_type" => Map.get(c, :creation_type, 0) || 0,
            "position" => round3([x, y, z]),
            "rotation" => round3([yaw, 0.0, 0.0]),
            "provenance" => "guess",
            "basis" => basis || @default_basis
          }

          {:ok, CustomSpawns.put(doc, "spawns", entry), %{"spawn" => id}}
        end)

      :error ->
        {:error, :unknown_creature}
    end
  end

  @doc """
  Move or turn the unit `ref` by `step` metres or `angle` degrees, `how` (`hows/0`) as seen from a
  player facing `player_yaw`. `{:ok, unit, before}` or `{:error, reason}`.
  """
  @spec nudge(non_neg_integer(), ref(), String.t(), number(), number(), number()) ::
          {:ok, unit(), map()} | {:error, term()}
  def nudge(world_id, ref, how, step, angle, player_yaw) when how in @hows do
    with %{} = u <- find(world_id, ref) || {:error, :not_found} do
      {position, rotation} =
        moved(u.position, u.rotation, how, step * 1.0, angle * 1.0, player_yaw * 1.0)

      set(world_id, ref, %{position: position, rotation: rotation})
    end
  end

  def nudge(_world_id, _ref, _how, _step, _angle, _yaw), do: {:error, :bad_direction}

  @doc false
  def moved([x, y, z], rotation, how, step, angle, yaw) do
    {fx, fz} = {-:math.sin(yaw), -:math.cos(yaw)}
    # Right of the facing: forward turned a quarter clockwise seen from above.
    {rx, rz} = {-fz, fx}
    [ry, rp, rr] = rotation
    a = angle * :math.pi() / 180

    case how do
      "forward" -> {[x + fx * step, y, z + fz * step], rotation}
      "back" -> {[x - fx * step, y, z - fz * step], rotation}
      "right" -> {[x + rx * step, y, z + rz * step], rotation}
      "left" -> {[x - rx * step, y, z - rz * step], rotation}
      "up" -> {[x, y + step, z], rotation}
      "down" -> {[x, y - step, z], rotation}
      "yaw_left" -> {[x, y, z], [normalise(ry + a), rp, rr]}
      "yaw_right" -> {[x, y, z], [normalise(ry - a), rp, rr]}
      "pitch_up" -> {[x, y, z], [ry, normalise(rp + a), rr]}
      "pitch_down" -> {[x, y, z], [ry, normalise(rp - a), rr]}
      "roll_left" -> {[x, y, z], [ry, rp, normalise(rr + a)]}
      "roll_right" -> {[x, y, z], [ry, rp, normalise(rr - a)]}
    end
  end

  @doc """
  Put the unit `ref` where the player stands, facing the player's way (`yaw`); its pitch and roll
  stay. `{:ok, unit, before}` or `{:error, reason}`.
  """
  @spec here(non_neg_integer(), ref(), {number(), number(), number()}, number()) ::
          {:ok, unit(), map()} | {:error, term()}
  def here(world_id, ref, {x, y, z}, yaw) do
    with %{} = u <- find(world_id, ref) || {:error, :not_found} do
      [_yaw, pitch, roll] = u.rotation
      set(world_id, ref, %{position: [x, y, z], rotation: [yaw * 1.0, pitch, roll]})
    end
  end

  @doc "Turn the unit `ref` to face `{x, _, z}` (the player). `{:ok, unit, before}` or `{:error, reason}`."
  @spec face(non_neg_integer(), ref(), {number(), number(), number()}) ::
          {:ok, unit(), map()} | {:error, term()}
  def face(world_id, ref, {px, _py, pz}) do
    with %{} = u <- find(world_id, ref) || {:error, :not_found} do
      [ux, _uy, uz] = u.position
      [_yaw, pitch, roll] = u.rotation
      yaw = if ux == px and uz == pz, do: 0.0, else: :math.atan2(-(px - ux), -(pz - uz))
      set(world_id, ref, %{rotation: [yaw, pitch, roll]})
    end
  end

  @doc """
  Set the unit's position and/or rotation (`%{position: [x, y, z], rotation: [y, p, r]}`).
  `{:ok, unit, before}` or `{:error, reason}`.
  """
  @spec set(non_neg_integer(), ref(), map(), String.t() | nil) ::
          {:ok, unit(), map()} | {:error, term()}
  def set(world_id, ref, changes, basis \\ nil) do
    change(world_id, fn doc -> edit(doc, world_id, ref, changes, basis) end)
  end

  @doc """
  Take the unit out of the world: a spawn entry is deleted, any other unit gets a move entry that
  retires it. `{:ok, unit, before}` (the unit as it was) or `{:error, reason}`.
  """
  @spec remove(non_neg_integer(), ref(), String.t() | nil) ::
          {:ok, unit(), map()} | {:error, term()}
  def remove(world_id, ref, basis \\ nil) do
    case find(world_id, ref) do
      nil ->
        {:error, :not_found}

      u ->
        result =
          change(world_id, fn doc ->
            case ref do
              %{"spawn" => id} -> {:ok, CustomSpawns.delete(doc, id), nil}
              _ -> edit(doc, world_id, ref, %{retire: true}, basis)
            end
          end)

        case result do
          {:ok, _gone, before} -> {:ok, u, before}
          error -> error
        end
    end
  end

  @doc "Write `doc` (one of the `before` documents) back and apply it to the world: undo."
  @spec restore(non_neg_integer(), map()) :: :ok | {:error, term()}
  def restore(world_id, doc) do
    with :ok <- CustomSpawns.write(doc) do
      BezgelorWorld.Portal.apply_custom_spawns(world_id)
      :ok
    end
  end

  # Read the document, let `fun` change it ({:ok, doc, ref} or {:error, _}), write and apply it.
  defp change(world_id, fun) do
    with {:ok, before} <- CustomSpawns.read(),
         {:ok, doc, ref} <- fun.(before),
         :ok <- CustomSpawns.write(doc) do
      BezgelorWorld.Portal.apply_custom_spawns(world_id)
      {:ok, ref && find(world_id, ref), before}
    end
  end

  defp edit(doc, _world_id, %{"spawn" => id} = ref, changes, basis) do
    case Enum.find(doc["spawns"], &(&1["id"] == id)) do
      nil ->
        {:error, :not_found}

      e ->
        e =
          e
          |> put_vector("position", changes[:position])
          |> put_vector("rotation", changes[:rotation])
          |> Map.put("basis", basis || e["basis"] || @default_basis)

        {:ok, CustomSpawns.put(doc, "spawns", e), ref}
    end
  end

  defp edit(doc, world_id, %{"creature_id" => cid, "from" => from} = ref, changes, basis) do
    existing =
      Enum.find(doc["moves"], fn m ->
        m["world_id"] == world_id and m["creature_id"] == cid and is_list(m["from"]) and
          BezgelorWorld.DesignedSpawns.near?(m["from"], from)
      end)

    m =
      existing ||
        %{
          "id" => CustomSpawns.new_id(doc, :move),
          "world_id" => world_id,
          "creature_id" => cid,
          "from" => round3(from),
          "provenance" => "guess"
        }

    m =
      m
      |> put_vector("to", changes[:position])
      |> put_vector("rotation", changes[:rotation])
      |> then(&if(changes[:retire], do: Map.put(&1, "retire", true), else: &1))
      |> Map.put("basis", basis || m["basis"] || @default_basis)

    {:ok, CustomSpawns.put(doc, "moves", m), if(changes[:retire], do: nil, else: ref)}
  end

  defp edit(_doc, _world_id, _ref, _changes, _basis), do: {:error, :bad_ref}

  defp put_vector(e, _key, nil), do: e
  defp put_vector(e, key, v), do: Map.put(e, key, round3(v))

  # -- the ref a request carries ------------------------------------------------------------

  @doc "A ref from a request's JSON, or :error."
  @spec ref(term()) :: {:ok, ref()} | :error
  def ref(%{"spawn" => id}) when is_binary(id) and byte_size(id) in 1..40,
    do: {:ok, %{"spawn" => id}}

  def ref(%{"creature_id" => cid, "from" => [x, y, z]})
      when is_integer(cid) and cid > 0 and is_number(x) and is_number(y) and is_number(z),
      do: {:ok, %{"creature_id" => cid, "from" => [x * 1.0, y * 1.0, z * 1.0]}}

  def ref(_), do: :error

  defp round3(v) when is_tuple(v), do: v |> Tuple.to_list() |> round3()
  defp round3(v), do: Enum.map(v, &Float.round(&1 * 1.0, 3))

  defp normalise(angle),
    do: angle - 2 * :math.pi() * Float.floor((angle + :math.pi()) / (2 * :math.pi()))
end

defmodule BezgelorWorld.Builder.Commands do
  @moduledoc """
  `/c build`: place and move NPCs and objects from chat (`BezgelorWorld.Builder`). The Field Kit's
  builder window runs the same actions (`BezgelorWorld.FieldKit.Requests`, ops `build.*`).

      /c build scan [radius]          the units around you, numbered (default 30 m)
      /c build select <n>             pick unit n of the last scan
      /c build search <name or id>    find a creature or object to place
      /c build place <creature id>    place it where you stand, facing your way; it is selected
      /c build move <forward|back|left|right|up|down> [metres]
      /c build move here              put the selected unit where you stand, facing your way
      /c build turn <left|right|pitch_up|pitch_down|roll_left|roll_right> [degrees]
      /c build face                   turn the selected unit to face you
      /c build remove                 take the selected unit out of the world
      /c build undo                   take back the last change

  The session keeps the last scan, the selected unit and the undo list (`:builder`), shared with
  the builder window.
  """

  alias BezgelorWorld.Builder

  @default_radius 30.0
  @default_step 0.5
  @default_angle 15.0
  @max_undo 30

  @doc "Run `/c build <args>`: `{lines, state}`."
  @spec run([String.t()], map()) :: {[String.t()], map()}
  def run(args, state) do
    case where(state.session_data) do
      {:ok, world_id, position, yaw} -> command(args, world_id, position, yaw, state)
      :error -> {["You can only build in the world."], state}
    end
  end

  defp command(["scan" | rest], world_id, position, _yaw, state) do
    radius = number(rest, @default_radius)
    units = Builder.scan(world_id, position, radius, 25)
    state = put(state, :scan, Enum.map(units, & &1.ref))

    lines =
      if units == [],
        do: ["No units within #{radius} m."],
        else:
          ["Units within #{radius} m (select one with /c build select <n>):"] ++
            (units
             |> Enum.with_index(1)
             |> Enum.map(fn {u, i} -> "#{i}. #{label(u)}, #{u.distance} m" end))

    {lines, state}
  end

  defp command(["select", n], _world_id, _position, _yaw, state) do
    scan = get(state, :scan) || []

    case Integer.parse(n) do
      {i, ""} when i >= 1 and i <= length(scan) ->
        {["Selected #{i}."], put(state, :selected, Enum.at(scan, i - 1))}

      _ ->
        {["Pick a number from the last /c build scan."], state}
    end
  end

  defp command(["search" | words], _world_id, _position, _yaw, state) do
    case Builder.search(Enum.join(words, " "), :all, 15) do
      [] -> {["Nothing found (give at least three letters, or an id)."], state}
      found -> {Enum.map(found, &"#{&1.id} #{&1.name} (type #{&1.entity_type})"), state}
    end
  end

  defp command(["place", id], world_id, position, yaw, state) do
    with {cid, ""} <- Integer.parse(id),
         {:ok, u, before} <- Builder.place(world_id, cid, position, yaw) do
      state = state |> push_undo(world_id, before) |> put(:selected, u && u.ref)
      {["Placed #{(u && label(u)) || cid}."], state}
    else
      {:error, :unknown_creature} -> {["No creature has the id #{id}."], state}
      {:error, reason} -> {[refusal(reason)], state}
      _ -> {["Give a creature id: /c build place <id>."], state}
    end
  end

  defp command(["move", "here"], world_id, position, yaw, state) do
    selected(state, &Builder.here(world_id, &1, position, yaw)) |> done(world_id, state)
  end

  defp command(["move", how | rest], world_id, _position, yaw, state)
       when how in ~w(forward back left right up down) do
    selected(state, fn ref ->
      Builder.nudge(
        world_id,
        ref,
        how,
        min(number(rest, @default_step), Builder.limits().step),
        0,
        yaw
      )
    end)
    |> done(world_id, state)
  end

  defp command(["turn", how | rest], world_id, _position, yaw, state)
       when how in ~w(left right pitch_up pitch_down roll_left roll_right) do
    how = if how in ["left", "right"], do: "yaw_" <> how, else: how

    selected(state, fn ref ->
      Builder.nudge(
        world_id,
        ref,
        how,
        0,
        min(number(rest, @default_angle), Builder.limits().angle),
        yaw
      )
    end)
    |> done(world_id, state)
  end

  defp command(["face"], world_id, position, _yaw, state) do
    selected(state, &Builder.face(world_id, &1, position)) |> done(world_id, state)
  end

  defp command(["remove"], world_id, _position, _yaw, state) do
    case selected(state, &Builder.remove(world_id, &1)) do
      {:ok, u, before} ->
        {["Removed #{label(u)}. /c build undo brings it back."],
         state |> push_undo(world_id, before) |> put(:selected, nil)}

      {:error, reason} ->
        {[refusal(reason)], state}
    end
  end

  defp command(["undo"], _world_id, _position, _yaw, state) do
    case undo(state) do
      {:ok, state} -> {["Took back the last change."], state}
      {:error, :nothing} -> {["Nothing to take back."], state}
      {:error, reason} -> {[refusal(reason)], state}
    end
  end

  defp command(_args, _world_id, _position, _yaw, state),
    do:
      {[
         "Usage: /c build scan|select|search|place|move|turn|face|remove|undo (see /c help build)."
       ], state}

  defp selected(state, fun) do
    case get(state, :selected) do
      nil -> {:error, :nothing_selected}
      ref -> fun.(ref)
    end
  end

  defp done({:ok, u, before}, world_id, state) do
    state = state |> push_undo(world_id, before) |> put(:selected, u && u.ref)

    {["#{(u && label(u)) || "Done"}" <> if(u, do: " at #{Enum.join(u.position, " ")}", else: "")],
     state}
  end

  defp done({:error, reason}, _world_id, state), do: {[refusal(reason)], state}

  # -- shared with the Field Kit requests --------------------------------------------------

  @doc "The player's world, position and facing yaw, or :error when not in the world."
  @spec where(map()) :: {:ok, non_neg_integer(), {float(), float(), float()}, float()} | :error
  def where(session) do
    with world_id when is_integer(world_id) <- session[:world_id],
         %{position: {_, _, _} = position} = entity <- session[:entity] do
      {yaw, _, _} = Map.get(entity, :rotation) || {0.0, 0.0, 0.0}
      {:ok, world_id, position, yaw * 1.0}
    else
      _ -> :error
    end
  end

  @doc """
  The unit the Field Kit's last builder change was made to, or nil: a request that names no unit
  means this one. Kept apart from `/c build select`, so chat and the add-on never mix them up.
  """
  @spec selected_ref(map()) :: map() | nil
  def selected_ref(state), do: get(state, :addon_selected)

  @doc "Remember `ref` (nil: nothing) as the Field Kit's unit."
  @spec select(map(), map() | nil) :: map()
  def select(state, ref), do: put(state, :addon_selected, ref)

  @doc "Remember `before` (the document before a change) for undo."
  @spec push_undo(map(), non_neg_integer(), map()) :: map()
  def push_undo(state, world_id, before),
    do: put(state, :undo, Enum.take([{world_id, before} | get(state, :undo) || []], @max_undo))

  @doc "Write back the document before the last change: `{:ok, state}` or `{:error, reason}`."
  @spec undo(map()) :: {:ok, map()} | {:error, term()}
  def undo(state) do
    case get(state, :undo) || [] do
      [] ->
        {:error, :nothing}

      [{world_id, doc} | rest] ->
        with :ok <- Builder.restore(world_id, doc), do: {:ok, put(state, :undo, rest)}
    end
  end

  @doc "A line for a reason a change was refused."
  @spec refusal(term()) :: String.t()
  def refusal(:not_found), do: "That unit is not in the world (any more): scan again."

  def refusal(:nothing_selected),
    do: "Select a unit first (/c build scan, then /c build select <n>)."

  def refusal(:unknown_creature), do: "No creature has that id."
  def refusal(problems) when is_list(problems), do: "Not saved: " <> Enum.join(problems, "; ")
  def refusal(other), do: "That did not work: #{inspect(other)}"

  @doc "A unit's name, id and state for a chat line."
  @spec label(map()) :: String.t()
  def label(u),
    do: "#{u.name} (#{u.creature_id}#{if u.state != "", do: ", " <> u.state, else: ""})"

  defp get(state, key), do: get_in(state.session_data, [:builder, key])

  defp put(state, key, value) do
    builder = Map.put(state.session_data[:builder] || %{}, key, value)
    %{state | session_data: Map.put(state.session_data, :builder, builder)}
  end

  defp number([n | _], default) do
    case Float.parse(n) do
      {v, ""} when v > 0 -> v
      _ -> default
    end
  end

  defp number(_, default), do: default
end

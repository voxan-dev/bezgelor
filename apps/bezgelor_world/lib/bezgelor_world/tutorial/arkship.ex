defmodule BezgelorWorld.Tutorial.Arkship do
  @moduledoc """
  The original arkship tutorials (the Gambler's Ruin, world 1537) as data and
  pure rules, the counterpart of `BezgelorWorld.Tutorial` for the New Player
  Experience. The spec is the `tutorial` block (variant `arkship`) of the
  world's instance data (`exile-arkship.json`, `tools/research/npe/gen_arkship.py`);
  docs/dungeons/exile-arkship.md has the research.

  The chain is ordinary quests with givers and receivers. What the server adds:

    * **The tram and the teleporters**: no Spell4 Teleport effect points into
      the map, and the client sends nothing on a pad, so when a "Ride the tram"
      / "Take the teleporter" EnterArea objective completes the player is moved
      to the next deck (`objective_teleports`).
    * **The Cryo Awakening Protocol's end**: completing it wakes the character
      in the Cryogenics Bay (`quest_teleports`).
    * **The departure**: a Departures Terminal (its yes/no client-side
      interaction answered) takes the player to the chosen zone once Rhoda's
      briefing is done.
    * **Prompts**: the tutorial popups and flag-1 communicator calls of the
      steps (`prompts`).

  Every function returns script actions, like `BezgelorWorld.Tutorial`.
  """

  alias BezgelorWorld.Quest.Info

  @accepted 1
  @achieved 2
  @completed 3
  @use_range 15.0

  @doc false
  def parse(t, doc) do
    %{
      variant: "arkship",
      world_id: doc["world_id"],
      faction: t["faction"],
      quest_teleports:
        for q <- t["quest_teleports"] || [] do
          %{quest: q["quest"], state: state_code(q["state"]), to: q["to"]}
        end,
      objective_teleports: Map.new(t["objective_teleports"] || [], &{&1["objective"], &1["to"]}),
      escorts: for(e <- t["escorts"] || [], do: %{quest: e["quest"], rescue: e["rescue"], deliver: e["deliver"]}),
      voyage: t["voyage"],
      departure_gate: t["departure_gate"] || 0,
      auto_objectives:
        for a <- t["auto_objectives"] || [] do
          %{quest: a["quest"], after: a["after"], objective: a["objective"]}
        end,
      departures:
        for d <- t["departures"] || [] do
          %{creature_id: d["creature_id"], destination: d["destination"], objective_id: d["objective_id"]}
        end,
      locations: Map.new(t["locations"] || %{}, fn {k, l} -> {k, location(l)} end),
      destinations: Map.new(t["destinations"] || %{}, fn {k, l} -> {k, location(l)} end),
      prompts:
        for p <- t["prompts"] || [] do
          %{
            on: String.to_atom(p["on"]),
            quest: p["quest"],
            index: p["index"],
            tutorials: p["tutorials"] || [],
            communicator: p["communicator"]
          }
        end,
      quest_ids: arkship_quests(doc)
    }
  end

  defp state_code("completed"), do: @completed
  defp state_code("achieved"), do: @achieved
  defp state_code(_), do: @accepted

  defp location(%{"position" => [x, y, z]} = l),
    do: %{
      world_id: l["world_id"],
      zone_id: l["zone_id"] || 0,
      position: {x / 1, y / 1, z / 1},
      rotation: {(l["yaw"] || 0) * :math.pi() / 180, 0.0, 0.0},
      label: l["label"]
    }

  # The quests of the map: the teleports' and the voyage.
  defp arkship_quests(doc) do
    t = doc["tutorial"] || %{}
    Enum.uniq([t["voyage"] | for(q <- t["quest_teleports"] || [], do: q["quest"])]) |> Enum.reject(&is_nil/1)
  end

  @doc "The player entered the map: the first visit's prompts (spawns come with the instance)."
  def arrival(spec, player, quests, _spawned?) do
    if Enum.all?(spec.quest_ids, &(quests.(&1) == nil)), do: prompts(spec, player, :arrival), else: []
  end

  @doc "A quest changed state."
  def quest_changed(spec, player, quest_id, new, _quests) do
    teleports =
      for %{quest: ^quest_id, state: ^new, to: to} <- spec.quest_teleports, action <- teleport(spec, player, to), do: action

    accepted = if new == @accepted, do: prompts(spec, player, {:accepted, quest_id}), else: []
    teleports ++ accepted
  end

  @doc """
  An objective progressed: a finished tram/teleporter step moves the player, and a step that
  nobody can do (`auto_objectives`: a cinematic, an event the server does not run) is credited
  once the step before it is done.
  """
  def objective_changed(spec, player, quest_id, index, quests, _construct?) do
    if objective_done?(quests, quest_id, index) do
      objective_id = objective_id(quest_id, index)

      teleport =
        case Map.get(spec.objective_teleports, objective_id) do
          to when is_binary(to) -> teleport(spec, player, to)
          _ -> []
        end

      teleport ++ auto_objectives(spec, player, quest_id, objective_id) ++ prompts(spec, player, {:objective, quest_id, index})
    else
      escort(spec, player, quest_id, index, quests)
    end
  end

  defp objective_id(quest_id, index) do
    with {:ok, info} <- Info.get(quest_id),
         %{id: id} <- Enum.at(info.objectives, index) do
      id
    else
      _ -> nil
    end
  end

  defp auto_objectives(_spec, _player, _quest_id, nil), do: []

  defp auto_objectives(spec, player, quest_id, objective_id) do
    for %{quest: ^quest_id, after: ^objective_id, objective: next} <- Map.get(spec, :auto_objectives, []),
        do: {:advance_objective, player.guid, next, 1}
  end

  # An escort objective's delivery (a planter reached) takes every rescued
  # follower along: the delivery count catches up with the rescue count.
  defp escort(spec, player, quest_id, index, quests) do
    with %{rescue: rescued, deliver: deliver} <- Enum.find(spec.escorts, &(&1.quest == quest_id)),
         {:ok, info} <- Info.get(quest_id),
         ^index <- Enum.find_index(info.objectives, &(&1.id == deliver)),
         rescue_index when is_integer(rescue_index) <- Enum.find_index(info.objectives, &(&1.id == rescued)),
         {_state, progress} <- quests.(quest_id) do
      missing = Enum.at(progress, rescue_index, 0) - Enum.at(progress, index, 0)
      if missing > 0, do: [{:advance_objective, player.guid, deliver, missing}], else: []
    else
      _ -> []
    end
  end

  @doc "A unit used: the Departures Terminals."
  def activated(spec, player, unit, _kind, quests) do
    with %{} = d <- Enum.find(spec.departures, &(&1.creature_id == unit.creature_id)),
         true <- near?(player, unit) do
      voyage = spec.voyage

      if state(quests, voyage) in [@accepted, @achieved] and objective_done?(quests, voyage, Map.get(spec, :departure_gate, 0)) do
        [{:advance_objective, player.guid, d.objective_id, 1} | travel(spec, player, d.destination)]
      else
        [{:log, :info, "[Tutorial] departure #{d.creature_id} refused: briefing not done"}]
      end
    else
      _ -> []
    end
  end

  @doc "The prompts for `:arrival`, `{:accepted, quest}`, `{:objective, quest, index}`."
  def prompts(spec, player, event) do
    for p <- spec.prompts, matches?(p, event), action <- prompt_actions(p, player), do: action
  end

  defp matches?(%{on: :arrival}, :arrival), do: true
  defp matches?(%{on: :accepted, quest: q}, {:accepted, q}), do: true
  defp matches?(%{on: :objective, quest: q, index: i}, {:objective, q, i}), do: true
  defp matches?(_, _), do: false

  defp prompt_actions(p, player) do
    tutorials = for id <- p.tutorials, do: {:tutorial, player.guid, id}

    calls =
      if p.communicator,
        do: [{:packet, player.guid, %BezgelorProtocol.Packets.World.ServerCommunicatorMessage{communicator_messages_id: p.communicator, check_conditions: true}}],
        else: []

    tutorials ++ calls
  end

  defp teleport(spec, player, key) do
    case Map.get(spec.locations, key) do
      nil -> [{:log, :warning, "[Tutorial] no location #{key}"}]
      loc -> [{:teleport, player.guid, Map.take(loc, [:world_id, :zone_id, :position, :rotation])}]
    end
  end

  defp travel(spec, player, key) do
    case Map.get(spec.destinations, key) do
      nil -> [{:log, :warning, "[Tutorial] no destination #{key}"}]
      loc -> [{:log, :info, "[Tutorial] #{player.name} departs for #{loc.label}"}, {:teleport, player.guid, Map.take(loc, [:world_id, :zone_id, :position, :rotation])}]
    end
  end

  defp state(quests, id) do
    case quests.(id) do
      {state, _} -> state
      nil -> nil
    end
  end

  defp objective_done?(quests, quest_id, index) do
    with {_state, progress} <- quests.(quest_id),
         {:ok, info} <- Info.get(quest_id),
         %{} = o <- Enum.at(info.objectives, index) do
      Enum.at(progress, index, 0) >= Info.max_progress(o)
    else
      _ -> false
    end
  end

  defp near?(%{position: {x1, y1, z1}}, %{position: {x2, y2, z2}}),
    do: :math.sqrt((x1 - x2) ** 2 + (y1 - y2) ** 2 + (z1 - z2) ** 2) <= @use_range

  defp near?(_, _), do: false
end

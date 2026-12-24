defmodule BezgelorWorld.Scripts.RiotInTheVoid.Run do
  @moduledoc """
  The run of Riot in the Void as data: `routes` of `riot-in-the-void.json` (written by
  `tools/research/riot_in_the_void.py`), and the rules that follow from it. Pure: nothing here touches the zone. The
  director (`Scripts.RiotInTheVoid`) asks this module what comes next and what a stage does.

  ## The branches

  Three plots run through the adventure: `"vadim"`, `"goldbough"` and `"jarak"`, each with one event for each of the
  five stages (`plots`). The path is the list of the stages played so far, oldest first, and `next/2` says what follows:

    * stage 1 and 2 are voted (votes 42 and 43);
    * stage 3 is the boss of a plot chosen in neither of them;
    * stage 4 is voted between the other two plots (vote 44, 50 or 51);
    * stage 5 is the finale of the plot that vote left out.

  ## A stage

      {"name": "...", "floor": "max_security", "groups": {name => group}, "triggers": [trigger]}

  A **group** is `units` (`id`, `at`, `yaw`) that come and go together, with a `faction` and the flags `aggro`,
  `passive`, `stationary` and `invulnerable`. A **trigger** is `{"on": condition, "do": [verb]}`; it fires once, or
  every time with `"repeat": true`. Conditions:

    * `"start"`, `"active:600"`, `"done:602"` - the event began, an objective became active or succeeded
    * `"cleared:guards"` - every unit of the group is dead
    * `"activated:27409"` - a player used a creature of that id; `"unit": {"cast": spell, "gone_ms": ms}` has the used
      unit cast the spell on itself and leave after that time
    * `"timer:wave_1"` - a timer the stage set

  Verbs:

    * `{"spawn": group}`
    * `{"fight": group, "faction": f}` - units that only stood there turn on the players
    * `{"calm": group}` - units that fought stop
    * `{"advance": objective}`, `{"activate": objective}`
    * `{"timer": name, "ms": ms}`
    * `{"siege": group, "objective": id, "by": [creature ids], "radius": r, "percent": p}` - each attacker within `r` of
      the group's unit that fights no player takes `p` percent off it every two seconds; at 0 the objective fails
  """

  alias BezgelorData.Instances

  @world 1437
  @plots ~w(vadim goldbough jarak)

  @doc "The routes of the instance data."
  def routes, do: (Instances.for_world(@world) || %{})["routes"] || %{}

  # -- the branches ----------------------------------------------------------------------------------------------------

  @doc "The plot and the stage number (1-5) of a stage event, or nil."
  def place(event) do
    Enum.find_value(@plots, fn plot ->
      case Enum.find_index(routes()["plots"][plot]["stages"], &(&1 == event)) do
        nil -> nil
        i -> {plot, i + 1}
      end
    end)
  end

  @doc "The event of a plot's stage."
  def event(plot, stage), do: Enum.at(routes()["plots"][plot]["stages"], stage - 1)

  @doc """
  What follows the stages `path` (oldest first): `{:vote, vote_id}`, `{:stage, event}` or `:finished`. When the first two
  stages were of one plot two bosses remain; `routes.rule.same_plot` names the one that comes.
  """
  def next([]), do: {:vote, 42}
  def next([_]), do: {:vote, 43}

  def next([_, _] = path) do
    case @plots -- plots(path) do
      [plot] -> {:stage, event(plot, 3)}
      _two -> {:stage, event(routes()["rule"]["same_plot"][plot(hd(path))], 3)}
    end
  end

  def next([_, _, boss]), do: {:vote, routes()["final_vote"][plot(boss)]}

  def next([_, _, boss, fourth]) do
    [plot] = @plots -- plots([boss, fourth])
    {:stage, event(plot, 5)}
  end

  def next(_path), do: :finished

  @doc "The stage events a vote offers, in the client's option order."
  def vote_options(vote), do: routes()["votes"][to_string(vote)]["options"]

  @doc "A path that leads to `event` by the rules (to start a stage out of order)."
  def path_to(event) do
    {plot, stage} = place(event)
    [a, b] = @plots -- [plot]

    path =
      if stage == 3,
        do: [event(a, 1), event(b, 2)],
        else: [event(plot, 1), event(b, 2), event(a, 3), event(b, 4)]

    Enum.take(path, stage - 1)
  end

  defp plot(event), do: event |> place() |> elem(0)
  defp plots(events), do: events |> Enum.map(&plot/1) |> Enum.uniq()

  # -- the stages and the reports ------------------------------------------------------------------------------------------

  @doc "A stage's data (the intro 178 is one too), or nil."
  def stage(event), do: routes()["stages"][to_string(event)]

  @doc "The report event after a stage, or nil (the finale has none)."
  def report(event) do
    Enum.find_value(routes()["reports"], fn {report, data} ->
      if event in data["after"], do: String.to_integer(report)
    end)
  end

  @doc "The report's data."
  def report_data(report), do: routes()["reports"][to_string(report)]

  @doc "The triggers of a stage for a condition, each with its index in the stage."
  def triggers(event, condition) do
    for {t, i} <- Enum.with_index((stage(event) || %{})["triggers"] || []),
        t["on"] == condition,
        do: {i, t}
  end

  @doc "A group of a stage."
  def group(event, name), do: stage(event)["groups"][name]

  @doc "The names of a stage's groups."
  def groups(event), do: Map.keys((stage(event) || %{})["groups"] || %{})

  @doc "The groups of a stage that beat another group's unit: `{group, victim, reach in metres}`."
  def beaten(event) do
    for {name, %{"beats" => victim, "reach" => reach}} <- stage(event)["groups"] || %{},
        do: {name, victim, reach}
  end

  @doc "The auto-attack spells of a prisoner, by what they hold."
  def blows(creature_id), do: routes()["weapons"]["blows"][to_string(creature_id)] || []

  @doc "The tag of a group's creatures."
  def tag(event, name), do: "#{event}:#{name}"

  @doc "A position of the data."
  def position([x, y, z]), do: {x / 1, y / 1, z / 1}

  @doc "The way to the controls of the siege's prisoner who starts at `position` (event 412 or 414), or nil."
  @spec way(pos_integer(), {float(), float(), float()}) :: [{float(), float(), float()}] | nil
  def way(event, {x, _y, z}) do
    ways =
      for {_name, group} <- stage(event)["groups"],
          %{"at" => [sx, _sy, sz], "way" => way} <- group["units"],
          abs(sx - x) < 0.5 and abs(sz - z) < 0.5,
          do: way

    with [way | _] <- ways, do: Enum.map(way, &position/1), else: (_ -> nil)
  end
end

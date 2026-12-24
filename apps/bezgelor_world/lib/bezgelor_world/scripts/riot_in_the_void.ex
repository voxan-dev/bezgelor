defmodule BezgelorWorld.Scripts.RiotInTheVoid do
  @moduledoc """
  Riot in the Void (world 1437, a Dominion adventure at level 15): a prison riot in five stages, each a public event. Runs
  once per instance. Where every value comes from: `docs/dungeons/riot-in-the-void.md`; the data are `routes` of
  `riot-in-the-void.json` and the events 178, 179, 403-417 and 449-456 of `public_event_dungeons.json`.

  ## The run

    1. **Intro** (event 178): Agent Triphon, the way through the prison, the Warden's briefing.
    2. **Main event 179** starts and holds the votes.
    3. **Five stages**: two votes, a boss, a vote, a finale. Which boss and which finale follow from the choices
       (`RiotInTheVoid.Run.next/1`). After each stage but the last the group meets the Warden's hologram.
    4. The finale completes event 179 and leaves an exit.

  A stage whose event fails (the shield generators were not rebooted in time, the controls were broken) starts again.

  The events count kills, activations, gatherings and timers by themselves; this module spawns a stage's units, runs its
  triggers and the sieges, and carries players in the elevator. The bosses and the other enemies are
  `Script.Encounter` data.

  A game master starts a stage out of order with the script signal `stage_<event>` (`stage_412`); the run goes on from
  there as if the group had got to it by its votes.
  """
  use BezgelorWorld.Script, map: 1437

  require Logger

  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Scripts.RiotInTheVoid.Run
  alias BezgelorWorld.Zone.PublicEvents

  @world 1437
  @intro 178
  @main 179
  @level 15
  @retry_ms 8_000
  @pause_ms 3_000
  @siege_ms 2_000
  # Between two blows of a prisoner who beats a guard or the controls.
  @swing_ms 2_000

  # -- load -------------------------------------------------------------------------------------------------------------

  @impl true
  def on_load(ctx) do
    Logger.info("[Adventure] Riot in the Void started", zone_id: @world)

    start_stage(
      %{
        started_at: now(ctx),
        event: nil,
        report: nil,
        path: [],
        fired: MapSet.new(),
        floor: nil,
        siege: nil,
        deaths: 0,
        main?: false,
        complete?: false
      },
      @intro
    )
  end

  # The weapon in a prisoner's hands, and the way of a siege's attackers.
  @impl true
  def on_add_to_map(%{type: :creature, creature_id: id, guid: guid, position: position}, ctx) do
    s = state(ctx)
    spell = Run.routes()["weapons"]["auras"][to_string(id)]
    aura = if spell, do: [{:apply_aura, guid, spell}], else: []

    way = if s.siege != nil and id in s.siege.by, do: Run.way(s.event, position)

    if way, do: aura ++ [{:move_path, guid, way, nil}], else: aura
  end

  def on_add_to_map(_unit, _ctx), do: :ok

  # -- the events' reports ------------------------------------------------------------------------------------------------

  @impl true
  def on_public_event_objective(event, objective, status, count, ctx) do
    s = state(ctx)

    condition =
      case status do
        :active when count == 0 -> "active:#{objective}"
        :succeeded -> "done:#{objective}"
        _ -> nil
      end

    if event == s.event and condition != nil, do: fire(s, condition), else: :ok
  end

  @impl true
  def on_public_event_vote(@main, vote, winner, ctx) do
    s = state(ctx)

    if s.event == nil and not s.complete? do
      options = Run.vote_options(vote)
      start_stage(s, Enum.at(options, winner) || hd(options))
    else
      :ok
    end
  end

  def on_public_event_vote(_event, _vote, _winner, _ctx), do: :ok

  @impl true
  def on_public_event_finish(@main, result, ctx) do
    s = state(ctx)
    event = PublicEvents.get(ctx.z).events[@main]
    points = if event, do: PublicEvent.medal_points(event), else: 0
    medal = if event && result == :success, do: PublicEvent.medal_tier(event, 0), else: 0

    for p <- Context.players(ctx) do
      Bezgelor.Events.emit(:instance_completed, %{
        character_id: p.character_id,
        world_id: @world,
        difficulty: 0,
        duration_s: div(now(ctx) - s.started_at, 1000),
        medal: medal,
        medal_points: points,
        deaths: s.deaths,
        challenges: 0,
        outcome: to_string(result)
      })
    end

    :ok
  end

  def on_public_event_finish(event, result, ctx) do
    s = state(ctx)

    cond do
      event == s.event -> stage_finished(s, event, result)
      event == s.report -> report_finished(s, event)
      true -> :ok
    end
  end

  defp stage_finished(s, event, :success) do
    Logger.info("[Adventure] Riot in the Void: #{Run.stage(event)["name"]} (#{event}) done",
      zone_id: @world
    )

    mechanic("stage #{event}", "done")
    s = %{s | event: nil, siege: nil}

    {more, s} =
      if event == @intro do
        begin_main(s)
      else
        s = %{s | path: s.path ++ [event]}

        if Run.next(s.path) == :finished,
          do: finish(s, event),
          else: start_report(s, Run.report(event))
      end

    {cleanup(event) ++ more, s}
  end

  defp stage_finished(s, event, _failure) do
    Logger.info(
      "[Adventure] Riot in the Void: #{Run.stage(event)["name"]} (#{event}) failed; it starts again in #{div(@retry_ms, 1000)} s",
      zone_id: @world
    )

    mechanic("stage #{event}", "failed")
    {cleanup(event) ++ [{:timer, {:start, event}, @retry_ms}], %{s | event: nil, siege: nil}}
  end

  defp cleanup(event) do
    timers =
      for %{"do" => verbs} <- Run.stage(event)["triggers"],
          %{"timer" => name} <- verbs,
          do: {:cancel_timer, {:stage, event, name}}

    [{:cancel_timer, :siege}, {:cancel_timer, :swing} | timers] ++
      for(name <- Run.groups(event), do: {:despawn, {:spawned, Run.tag(event, name)}})
  end

  defp report_finished(s, report) do
    {[{:despawn, {:spawned, Run.tag(report, "warden")}}, {:timer, :next, @pause_ms}],
     %{s | report: nil}}
  end

  # -- the run -----------------------------------------------------------------------------------------------------------

  defp begin_main(%{main?: true} = s), do: {[], s}

  defp begin_main(s) do
    # (the gate before the Yard is open by now, unless a game master skipped the intro)
    {[{:public_event, :start, @main}, open(Run.routes()["gate"]["creature_id"])] ++
       spawn_units(Run.routes()["riot"], "riot") ++ [{:timer, :next, @pause_ms}],
     %{s | main?: true}}
  end

  defp start_stage(s, event) do
    stage = Run.stage(event)

    Logger.info(
      "[Adventure] Riot in the Void: stage #{length(s.path) + 1} is #{stage["name"]} (#{event})",
      zone_id: @world
    )

    mechanic("stage #{event}", "started")
    s = %{s | event: event, fired: MapSet.new(), siege: nil, floor: stage["floor"] || s.floor}
    {actions, s} = fire(s, "start")
    swings = if Run.beaten(event) != [], do: [{:timer, :swing, @swing_ms}], else: []
    {[{:public_event, :start, event} | actions] ++ swings, s}
  end

  defp start_report(s, report) do
    {[
       {:public_event, :start, report}
       | spawn_units(Run.report_data(report), Run.tag(report, "warden"), %{
           passive: true,
           stationary: true,
           invulnerable: true
         })
     ], %{s | report: report}}
  end

  defp next(s) do
    case Run.next(s.path) do
      {:vote, vote} -> {[{:public_event, :vote, @main, {vote, 0}}], s}
      {:stage, event} -> start_stage(s, event)
      :finished -> {[], s}
    end
  end

  defp finish(s, event) do
    Logger.info("[Adventure] Riot in the Void cleared (#{s.deaths} deaths)", zone_id: @world)
    exit = Run.routes()["exit"]

    {[
       {:public_event, :advance, @main, Run.routes()["main"]["objective"], 1},
       {:spawn, exit["creature_id"], Run.position(exit["at"][to_string(event)]),
        %{
          tag: "exit",
          entity_type: exit["entity_type"],
          display_info: exit["display_info"],
          faction: 219
        }}
     ], %{s | complete?: true}}
  end

  # -- timers --------------------------------------------------------------------------------------------------------------

  @impl true
  def on_timer(:next, _data, ctx) do
    s = state(ctx)
    if s.event == nil and s.report == nil and not s.complete?, do: next(s), else: :ok
  end

  def on_timer({:start, event}, _data, ctx) do
    s = state(ctx)

    if s.event == nil and s.report == nil and not s.complete?,
      do: start_stage(s, event),
      else: :ok
  end

  def on_timer({:stage, event, name}, _data, ctx) do
    s = state(ctx)
    if s.event == event, do: fire(s, "timer:#{name}"), else: :ok
  end

  def on_timer({:gone, guid}, _data, _ctx), do: [{:despawn, guid}]
  def on_timer(:siege, _data, ctx), do: siege_step(state(ctx), ctx)
  def on_timer(:swing, _data, ctx), do: swing_step(state(ctx), ctx)
  def on_timer(_name, _data, _ctx), do: :ok

  # -- triggers ------------------------------------------------------------------------------------------------------------

  defp fire(s, condition) do
    Enum.reduce(Run.triggers(s.event, condition), {[], s}, fn {i, t}, {actions, s} ->
      if t["repeat"] != true and i in s.fired do
        {actions, s}
      else
        Enum.reduce(t["do"], {actions, %{s | fired: MapSet.put(s.fired, i)}}, fn verb,
                                                                                 {actions, s} ->
          {more, s} = verb(verb, s)
          {actions ++ more, s}
        end)
      end
    end)
  end

  defp verb(%{"spawn" => name}, s),
    do: {spawn_units(Run.group(s.event, name), Run.tag(s.event, name)), s}

  defp verb(%{"open" => door}, s), do: {[open(door)], s}

  defp verb(%{"fight" => name, "faction" => faction}, s) do
    ref = {:spawned, Run.tag(s.event, name)}

    {[
       {:set_faction, ref, faction},
       {:set_flags, ref, %{passive: false, stationary: false, invulnerable: false}},
       {:settle, ref}
     ], s}
  end

  defp verb(%{"calm" => name}, s) do
    ref = {:spawned, Run.tag(s.event, name)}
    {[{:set_flags, ref, %{passive: true}}, {:evade, ref}], s}
  end

  defp verb(%{"advance" => objective}, s),
    do: {[{:public_event, :advance, s.event, objective, 1}], s}

  defp verb(%{"activate" => objective}, s),
    do: {[{:public_event, :activate, s.event, objective}], s}

  defp verb(%{"timer" => name, "ms" => ms}, s), do: {[{:timer, {:stage, s.event, name}, ms}], s}

  defp verb(%{"siege" => name} = v, s) do
    [unit] = Run.group(s.event, name)["units"]

    siege = %{
      tag: Run.tag(s.event, name),
      at: Run.position(unit["at"]),
      objective: v["objective"],
      by: v["by"],
      radius: v["radius"],
      percent: v["percent"],
      left: 100
    }

    {[{:public_event, :set, s.event, {siege.objective, 100}}, {:timer, :siege, @siege_ms}],
     %{s | siege: siege}}
  end

  # The doors of a Creature2 row: the client keeps the map's own door shut until its unit says open.
  defp open(creature_id), do: {:door, {:creature_id, creature_id}, :open}

  defp spawn_units(group, tag, flags \\ %{}) do
    flags =
      for key <- ~w(passive stationary invulnerable),
          group[key],
          into: flags,
          do: {String.to_existing_atom(key), true}

    spawns =
      for unit <- group["units"] do
        opts = %{
          tag: tag,
          level: @level,
          yaw: unit["yaw"] * :math.pi() / 180,
          faction: group["faction"] || 219
        }

        opts = if group["aggro"], do: Map.put(opts, :aggro, true), else: opts

        # A device of a checklist objective has its own index: without one the client takes them all for the first.
        opts =
          if index = unit["checklist"], do: Map.put(opts, :quest_checklist_idx, index), else: opts

        {:spawn, unit["id"], Run.position(unit["at"]), opts}
      end

    if flags == %{}, do: spawns, else: spawns ++ [{:set_flags, {:spawned, tag}, flags}]
  end

  # -- the prisoners who beat a guard or the controls ------------------------------------------------------------------------

  # The blows are for show: what they do to the controls is the siege's own (`siege_step/2`).
  defp swing_step(%{event: nil}, _ctx), do: :ok

  defp swing_step(s, ctx) do
    blows =
      for {name, victim, reach} <- Run.beaten(s.event),
          [target | _] <- [Context.spawned(ctx, Run.tag(s.event, victim))],
          %{alive?: true, position: at} <- [Context.creature(ctx, target)],
          guid <- Context.spawned(ctx, Run.tag(s.event, name)),
          %{alive?: true, in_combat?: false} = c <- [Context.creature(ctx, guid)],
          Context.distance(c.position, at) <= reach,
          [_ | _] = blows <- [Run.blows(c.creature_id)],
          do: {:cast, guid, Enum.random(blows), target, visual_only: true}

    blows ++ [{:timer, :swing, @swing_ms}]
  end

  # -- the sieges of Void's Gate and the Master Control Room ----------------------------------------------------------------

  defp siege_step(%{siege: nil}, _ctx), do: :ok

  defp siege_step(%{siege: siege} = s, ctx) do
    attackers =
      for id <- siege.by,
          c <- Context.creatures(ctx, id),
          c.alive? and not c.in_combat? and Context.distance(c.position, siege.at) <= siege.radius,
          do: c

    left = max(siege.left - siege.percent * length(attackers), 0)
    s = %{s | siege: %{siege | left: left}}

    cond do
      left == siege.left ->
        {[{:timer, :siege, @siege_ms}], s}

      left == 0 ->
        {[{:kill, {:spawned, siege.tag}}, {:public_event, :fail, s.event, siege.objective}], s}

      true ->
        {[
           {:set_health, {:spawned, siege.tag}, {:pct, left}},
           {:public_event, :set, s.event, {siege.objective, left}},
           {:timer, :siege, @siege_ms}
         ], s}
    end
  end

  # -- deaths and activations -----------------------------------------------------------------------------------------------

  @impl true
  def on_unit_death(%{type: :player}, _killer, ctx),
    do: {[], Map.update!(state(ctx), :deaths, &(&1 + 1))}

  def on_unit_death(%{type: :creature, guid: guid}, _killer, ctx) do
    s = state(ctx)

    cleared =
      if s.event, do: Enum.find(Run.groups(s.event), &cleared?(ctx, Run.tag(s.event, &1), guid))

    if cleared, do: fire(s, "cleared:#{cleared}"), else: :ok
  end

  def on_unit_death(_unit, _killer, _ctx), do: :ok

  # The dying creature was the last of its group.
  defp cleared?(ctx, tag, dying) do
    guids = Context.spawned(ctx, tag)

    dying in guids and
      Enum.all?(guids, &(&1 == dying or not match?(%{alive?: true}, Context.creature(ctx, &1))))
  end

  @impl true
  def on_activate(player, %{creature_id: id, guid: guid}, _kind, ctx) when is_integer(id) do
    s = state(ctx)
    elevators = Run.routes()["elevators"]

    cond do
      id == elevators["main"]["creature_id"] and s.floor != nil ->
        [carry(player, elevators["floors"][s.floor]["at"])]

      id == elevators["back"] ->
        [carry(player, elevators["main"]["at"])]

      s.event != nil ->
        used(s, id, guid)

      true ->
        :ok
    end
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  defp carry(player, at), do: {:push, player.guid, Run.position(at), loading_screen: true}

  defp used(s, id, guid) do
    condition = "activated:#{id}"

    unit =
      for {_i, %{"unit" => u}} <- Run.triggers(s.event, condition),
          action <- [{:cast, guid, u["cast"], :self}, {:timer, {:gone, guid}, u["gone_ms"]}] do
        action
      end

    {actions, s} = fire(s, condition)
    {unit ++ actions, s}
  end

  # -- the game master's shortcut --------------------------------------------------------------------------------------------

  @impl true
  def on_signal("stage_" <> event, _data, ctx) do
    s = state(ctx)

    with {event, ""} <- Integer.parse(event), {_plot, _stage} <- Run.place(event) do
      {main, s} = begin_main(s)

      stop =
        for running <- [s.event, s.report],
            running != nil,
            do: {:public_event, :stop, running, :reset}

      clean = if s.event, do: cleanup(s.event), else: []
      warden = if s.report, do: [{:despawn, {:spawned, Run.tag(s.report, "warden")}}], else: []

      # (after a moment: the end of the stopped event is heard first, which may be the same stage's)
      {main ++ stop ++ clean ++ warden ++ [{:cancel_timer, :next}, {:timer, {:start, event}, 200}],
       %{s | event: nil, report: nil, siege: nil, path: Run.path_to(event), complete?: false}}
    else
      _ -> :ok
    end
  end

  def on_signal(_name, _data, _ctx), do: :ok

  defp mechanic(name, outcome),
    do:
      Bezgelor.Events.emit(:encounter_mechanic, %{
        character_id: nil,
        name: "Riot in the Void",
        mechanic: name,
        outcome: outcome
      })
end

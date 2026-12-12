defmodule BezgelorWorld.Scripts.ExoLab14Purifiers do
  @moduledoc """
  Breaching Security (4828), Exo-Lab 14 in Algoroc: "Eliminate the Purifiers inside Exo-Lab 14" (objective 6883,
  TargetGroup 10963: Purifier Mark I 21009 and Purifier Mark II 21571). In retail the Purifiers come only after the
  Avatar Control Panel (22115) is used (objective 7778): Purifier Mark I steps out of its chamber, walks to the middle
  of the room and turns hostile; once it is dead, Purifier Mark II does the same. A retail recording of the lab and a
  client test show it; Jabbithole's sightings put Mark I's chamber at the south end of the room (5060, -1226, -4257) and
  Mark II's at the north end (5055, -1226, -4176), 3 m above the floor, and both fights in the middle.

  The script starts the Purifiers when a player uses the panel, or when a player whose panel step is done and whose
  Purifier step is not stands in the room (a player who left and came back finds them again). While they walk they are
  neutral (faction 219, as the Creature2 rows have it) and cannot be hurt; in the middle they take the faction of the
  lab's other Eldan constructs (763, the captured Eldan Probebots 35216) and attack. With no player left in the room
  they are removed and the sequence starts again. The walk speed and the timing are designed.

  It is the public event "Security Avatar Shutdown" (PublicEvent 245, world 51, 5 minutes; the retail recording shows
  its tracker). None of its objectives starts active (no 0x01 flag) and its kill objectives name no creature, so the
  script drives it: "Listen to the Security Avatar" (4681) while Mark I walks out, "Eliminate the avatar's Purifier"
  (978), "Listen to the Security Avatar" (4682) while Mark II walks out, "Eliminate the avatar's second Purifier" (979),
  then "Deactivate the Caretaker using the Eldan Control Panel" (980: ActivateTargetGroup 4267, which is the panel
  22115; the event credits that use itself, and 980 completes the event). The objectives' markers are the Purifiers'
  chambers (WorldLocation2 15868 and 15869) and the panel (16147). The room's Security Avatar (18412), which the panel summons behind it, speaks its client lines
  (ServerStoryTextUnit, with their visuals) at each step; which line falls at which step is designed from their
  texts.
  """
  use BezgelorWorld.Script, map: 51

  alias BezgelorWorld.Script.Context

  @quest 4828
  @panel 22_115
  @mark_1 21_009
  @mark_2 21_571
  @level 14
  @neutral 219
  @hostile 763
  # Jabbithole's sightings, height less 0.9 as the lab's other units (designed_spawns.json, CORRECTED_PLACES).
  @chambers %{mark_1: {5060.0, -1226.9, -4257.0}, mark_2: {5055.0, -1226.9, -4176.0}}
  @middle {5058.0, -1229.9, -4216.0}
  @room 60.0
  @walk_speed 3.0
  @check_ms 3_000

  @event 245
  # The Security Avatar of this room (Creature2 18412, "... - ROOMTHREE"), summoned by the panel ("Access the Avatar
  # Control Panel to summon the Caretaker", 7778): a red head behind the panel, where Jabbithole saw it (5024, -1223,
  # -4219), facing the room; height the sighting's less 0.9, sent at that height.
  @avatar_id 18_412
  @avatar_at {5024.0, -1223.9, -4219.0}
  @avatar {:alive, {:spawned, :avatar}}
  @shutdown_ms 6_000
  # The Security Avatar's lines (localized text ids).
  @lines %{
    start: 315_114,
    walk_1: 315_117,
    arrive_1: 315_129,
    dead_1: 315_173,
    walk_2: 315_174,
    arrive_2: 315_179,
    dead_2: 315_181,
    shutdown: 315_191
  }

  def creatures, do: [@mark_1, @mark_2]
  def chambers, do: @chambers
  def middle, do: @middle

  @impl true
  def on_load(_ctx), do: [{:timer, :check, @check_ms}]

  @impl true
  def on_activate(%{guid: guid}, %{creature_id: @panel}, kind, ctx)
      when kind in [:activate, :plain] do
    # Not for the last step (7779, the same panel again once the Purifiers are dead).
    objectives = Context.quest_objectives(ctx, guid, @quest)

    cond do
      Context.quest_state(ctx, guid, @quest) != 1 ->
        :ok

      is_nil(Context.state(ctx)) and match?([_, 0 | _], objectives) ->
        start(:mark_1)

      # The last step: the panel shuts the avatar down (the event's objective 980 is credited by the use).
      match?([_, done | _] when done > 0, objectives) ->
        [line(:shutdown), {:timer, :avatar_gone, @shutdown_ms}]

      true ->
        :ok
    end
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  @impl true
  def on_timer(:check, _data, ctx) do
    tick = {:timer, :check, @check_ms}
    players = Context.players_in_range(ctx, @middle, @room)

    case Context.state(ctx) do
      nil ->
        if Enum.any?(players, &waiting?(ctx, &1.guid)),
          do: {[tick | elem(start(:mark_1), 0)], :mark_1},
          else: [tick]

      _phase when players == [] ->
        {[
           tick,
           {:despawn, {:alive, {:spawned, :mark_1}}},
           {:despawn, {:alive, {:spawned, :mark_2}}},
           {:despawn, @avatar}
         ], nil}

      _ ->
        [tick]
    end
  end

  def on_timer(:avatar_gone, _data, ctx) do
    if is_nil(Context.state(ctx)), do: [{:despawn, @avatar}], else: :ok
  end

  def on_timer({:walk, phase}, _data, ctx) do
    if Context.state(ctx) == phase,
      do: [
        {:move_to, {:alive, {:spawned, phase}}, @middle, @walk_speed},
        line(step(phase, :walk))
      ],
      else: :ok
  end

  def on_timer({:arrive, phase}, _data, ctx) do
    if Context.state(ctx) == phase do
      who = {:alive, {:spawned, phase}}

      attack =
        case Context.players_in_range(ctx, @middle, @room) do
          [] ->
            []

          players ->
            [
              {:fixate, who, Enum.min_by(players, &Context.distance(&1.position, @middle)).guid,
               2_000}
            ]
        end

      {listen, kill} = if phase == :mark_1, do: {4681, 978}, else: {4682, 979}

      [
        line(step(phase, :arrive)),
        {:public_event, :advance, @event, listen, 1},
        {:public_event, :activate, @event, kill},
        {:set_faction, who, @hostile},
        {:set_flags, who, %{invulnerable: false, untargetable: false, passive: false}},
        {:settle, who}
      ] ++ attack
    else
      :ok
    end
  end

  @impl true
  def on_unit_death(%{type: :creature, guid: guid}, _killer, ctx) do
    phase = Context.state(ctx)

    if phase in [:mark_1, :mark_2] and guid in Context.spawned(ctx, phase) do
      case phase do
        :mark_1 ->
          {actions, phase} = start(:mark_2)
          {[line(:dead_1), {:public_event, :advance, @event, 978, 1} | actions], phase}

        :mark_2 ->
          {[
             line(:dead_2),
             {:public_event, :advance, @event, 979, 1},
             {:public_event, :activate, @event, 980}
           ], nil}
      end
    else
      :ok
    end
  end

  def on_unit_death(_unit, _killer, _ctx), do: :ok

  # The panel step is done and the Purifier step is not.
  defp waiting?(ctx, guid) do
    Context.quest_state(ctx, guid, @quest) == 1 and
      match?([done, 0 | _] when done > 0, Context.quest_objectives(ctx, guid, @quest))
  end

  defp line(key), do: {:yell, @avatar, {:line, Map.fetch!(@lines, key)}}

  defp step(:mark_1, what), do: String.to_existing_atom("#{what}_1")
  defp step(:mark_2, what), do: String.to_existing_atom("#{what}_2")

  # The event's first step with Mark I (it starts the event, or finds it running); Mark II's with its Listen step.
  defp event_start(:mark_1),
    do: [
      {:despawn, @avatar},
      {:spawn, @avatar_id, @avatar_at,
       %{tag: :avatar, faction: @neutral, yaw: -:math.pi() / 2, keep_height: true, level: @level}},
      {:public_event, :start, @event},
      {:public_event, :activate, @event, 4681},
      line(:start)
    ]

  defp event_start(:mark_2), do: [{:public_event, :activate, @event, 4682}]

  defp start(phase) do
    {x, _y, z} = chamber = Map.fetch!(@chambers, phase)
    {mx, _my, mz} = @middle
    creature = if phase == :mark_1, do: @mark_1, else: @mark_2
    walk_ms = trunc(Context.distance(chamber, @middle) / @walk_speed * 1000)

    {event_start(phase) ++
       [
         {:spawn, creature, chamber,
          %{tag: phase, level: @level, faction: @neutral, yaw: :math.atan2(-(mx - x), -(mz - z))}},
         {:set_flags, {:spawned, phase},
          %{invulnerable: true, untargetable: true, passive: true}},
         {:timer, {:walk, phase}, 1_000},
         {:timer, {:arrive, phase}, 1_000 + walk_ms}
       ], phase}
  end
end

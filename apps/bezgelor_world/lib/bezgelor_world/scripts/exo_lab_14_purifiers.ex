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

  def creatures, do: [@mark_1, @mark_2]
  def chambers, do: @chambers
  def middle, do: @middle

  @impl true
  def on_load(_ctx), do: [{:timer, :check, @check_ms}]

  @impl true
  def on_activate(%{guid: guid}, %{creature_id: @panel}, kind, ctx) when kind in [:activate, :plain] do
    # Not for the last step (7779, the same panel again once the Purifiers are dead).
    if is_nil(Context.state(ctx)) and Context.quest_state(ctx, guid, @quest) == 1 and
         match?([_, 0 | _], Context.quest_objectives(ctx, guid, @quest)),
       do: start(:mark_1)
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  @impl true
  def on_timer(:check, _data, ctx) do
    tick = {:timer, :check, @check_ms}
    players = Context.players_in_range(ctx, @middle, @room)

    case Context.state(ctx) do
      nil ->
        if Enum.any?(players, &waiting?(ctx, &1.guid)), do: {[tick | elem(start(:mark_1), 0)], :mark_1}, else: [tick]

      _phase when players == [] ->
        {[tick, {:despawn, {:alive, {:spawned, :mark_1}}}, {:despawn, {:alive, {:spawned, :mark_2}}}], nil}

      _ ->
        [tick]
    end
  end

  def on_timer({:walk, phase}, _data, ctx) do
    if Context.state(ctx) == phase, do: [{:move_to, {:alive, {:spawned, phase}}, @middle, @walk_speed}], else: :ok
  end

  def on_timer({:arrive, phase}, _data, ctx) do
    if Context.state(ctx) == phase do
      who = {:alive, {:spawned, phase}}

      attack =
        case Context.players_in_range(ctx, @middle, @room) do
          [] -> []
          players -> [{:fixate, who, Enum.min_by(players, &Context.distance(&1.position, @middle)).guid, 2_000}]
        end

      [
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
        :mark_1 -> start(:mark_2)
        :mark_2 -> {[], nil}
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

  defp start(phase) do
    {x, _y, z} = chamber = Map.fetch!(@chambers, phase)
    {mx, _my, mz} = @middle
    creature = if phase == :mark_1, do: @mark_1, else: @mark_2
    walk_ms = trunc(Context.distance(chamber, @middle) / @walk_speed * 1000)

    {[
       {:spawn, creature, chamber,
        %{tag: phase, level: @level, faction: @neutral, yaw: :math.atan2(-(mx - x), -(mz - z))}},
       {:set_flags, {:spawned, phase}, %{invulnerable: true, untargetable: true, passive: true}},
       {:timer, {:walk, phase}, 1_000},
       {:timer, {:arrive, phase}, 1_000 + walk_ms}
     ], phase}
  end
end

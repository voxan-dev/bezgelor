defmodule BezgelorWorld.Scripts.NorthernWildsCinematics do
  @moduledoc """
  The Northern Wilds' story (world 426): what plays a cinematic to the player who does it.

    * "Contact with Thayd" (3673), its last signal flare: the rescue ship comes and is shot down
      (`BezgelorWorld.Cinematic.NorthernWildsSadiesDeath`, GC174). It plays when the quest goes from Accepted to
      Achieved. The ship's wreck lies there from then on (`BezgelorWorld.Zone.VisibilityGates`), where the scene has
      the ship still standing: this player sees it when the scene ends or is skipped;
    * "More Important Than Revenge" (3963), its step at the Ship Controls (objective 5201): the ships leave Camp Icefury
      (`BezgelorWorld.Cinematic.NorthernWildsDeparture`), and then the player lands in Algoroc;
    * the Explorer missions "Signal for Help" (158), "Direct Survivors to Camp" (35) and "Sniper Support" (36): the view
      from the place reached (`BezgelorWorld.Cinematic.NorthernWildsVistas`).

  The arrival is `BezgelorWorld.Scripts.NorthernWildsMapScript`'s and the Ancient Tower
  `BezgelorWorld.Scripts.NorthernWildsEmpoweredTower`'s.

  The ships' step moves the player by itself (`BezgelorWorld.ObjectiveTeleports`). This script keeps them until the
  cinematic ends or they skip it, or `hold_ms/0` after it started if the client never reports it, as
  `BezgelorWorld.Scripts.LevianBayCinematics` does.
  """
  use BezgelorWorld.Script, map: 426

  alias BezgelorWorld.Cinematic.{
    NorthernWildsDeparture,
    NorthernWildsDirectSurvivors,
    NorthernWildsSadiesDeath,
    NorthernWildsSignalForHelp,
    NorthernWildsSniperSupport
  }

  @accepted 1
  @achieved 2

  @contact_with_thayd 3673
  # The three pieces and the fires.
  @wreck [13_659, 13_660, 13_661, 13_662]
  @departure 5201
  @vistas %{
    158 => NorthernWildsSignalForHelp,
    35 => NorthernWildsDirectSurvivors,
    36 => NorthernWildsSniperSupport
  }
  # After the cinematic's own length, for a client that never reports its end (designed).
  @grace_ms 5_000

  @doc "How long after Sadie's death starts its wreck shows at the latest (ms)."
  def wreck_ms, do: NorthernWildsSadiesDeath.duration_ms() + @grace_ms

  @doc "How long after the departure starts the player leaves at the latest (ms)."
  def hold_ms, do: NorthernWildsDeparture.duration_ms() + @grace_ms

  @impl true
  def on_quest_state_change(%{guid: guid}, @contact_with_thayd, @achieved, @accepted, _ctx),
    do:
      Enum.map(@wreck, &{:hide_from, guid, {:creature_id, &1}}) ++
        [
          {:cinematic, guid, NorthernWildsSadiesDeath},
          {:timer, {:wreck, guid}, wreck_ms(), guid}
        ]

  def on_quest_state_change(_player, _quest_id, _new, _old, _ctx), do: :ok

  @impl true
  def on_path_mission_complete(guid, mission, _ctx) when is_map_key(@vistas, mission),
    do: [{:cinematic, guid, @vistas[mission]}]

  def on_path_mission_complete(_guid, _mission, _ctx), do: :ok

  @impl true
  def on_objective_teleport(guid, @departure, ctx) do
    {[
       {:cinematic, guid, NorthernWildsDeparture},
       {:timer, {:departed, guid}, hold_ms(), guid}
     ], MapSet.put(leaving(ctx), guid)}
  end

  def on_objective_teleport(_guid, _objective_id, _ctx), do: :ok

  @impl true
  def on_cinematic_end(guid, NorthernWildsDeparture, ctx), do: departed(guid, ctx)

  def on_cinematic_end(guid, NorthernWildsSadiesDeath, _ctx),
    do: [{:cancel_timer, {:wreck, guid}} | show_wreck(guid)]

  def on_cinematic_end(_guid, _cinematic, _ctx), do: :ok

  @impl true
  def on_timer({:departed, guid}, guid, ctx), do: departed(guid, ctx)
  def on_timer({:wreck, guid}, guid, _ctx), do: show_wreck(guid)
  def on_timer(_name, _data, _ctx), do: :ok

  # A player who goes another way meanwhile (logged out) is not sent on later.
  @impl true
  def on_remove_from_map(%{guid: guid}, ctx) do
    if MapSet.member?(leaving(ctx), guid),
      do: {[{:cancel_timer, {:departed, guid}}], MapSet.delete(leaving(ctx), guid)},
      else: :ok
  end

  # (a test command plays the cinematic too: that moves nobody)
  defp departed(guid, ctx) do
    if MapSet.member?(leaving(ctx), guid) do
      {[{:cancel_timer, {:departed, guid}}, {:objective_teleport, guid, @departure}],
       MapSet.delete(leaving(ctx), guid)}
    else
      :ok
    end
  end

  defp show_wreck(guid), do: Enum.map(@wreck, &{:show_to, guid, {:creature_id, &1}})

  defp leaving(ctx), do: state(ctx) || MapSet.new()
end

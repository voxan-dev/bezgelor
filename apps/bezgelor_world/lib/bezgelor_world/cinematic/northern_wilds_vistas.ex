defmodule BezgelorWorld.Cinematic.NorthernWildsVistas do
  @moduledoc """
  The views from three high places of the Northern Wilds, each shown to an Explorer whose path mission there is done
  (`BezgelorWorld.Scripts.NorthernWildsCinematics`):

    * "Signal for Help" (158): Spline2 9348, 14.933 s. Retail: https://www.youtube.com/watch?v=QScgJtxNp0M&t=871s
    * "Direct Survivors to Camp" (35): 9351, 9.633 s. https://www.youtube.com/watch?v=QScgJtxNp0M&t=2393s
    * "Sniper Support" (36): 9354, 13.3 s. https://www.youtube.com/watch?v=QScgJtxNp0M&t=2778s

  Each is one camera over the world as it is: the player's own character and everyone near are in it. No capture holds them: the
  cameras were found by their places and lengths, which are the video's. The game's own sounds go on: the client's
  "Generic_Vistas" sound (SoundEvent 59014) belongs to no VisualEffect, so there is no known way to play it.

  Guessed: the fades.
  """
  import BezgelorWorld.Cinematic

  alias BezgelorProtocol.Packets.World

  @doc "The view along the camera `spline`, `duration` ms long."
  def view(spline, duration) do
    new(id: 0, duration: duration, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, 1500, 0, 1500))
    |> end_transition(transition(duration - 1000, 0x0, 0, 1000, 0, 1000))
    |> add_spline_shots([{spline, 0}])
    |> add_keyframes([
      # (unit 0 is everyone: a cinematic starts with them hidden)
      %World.ServerCinematicActorVisibility{delay: 0, unit_id: 0, hide: false}
    ])
  end
end

defmodule BezgelorWorld.Cinematic.NorthernWildsSignalForHelp do
  @moduledoc "The view of \"VISTA: Signal for Help\" (`BezgelorWorld.Cinematic.NorthernWildsVistas`)."
  use BezgelorWorld.Cinematic

  @impl true
  def build(_viewer), do: BezgelorWorld.Cinematic.NorthernWildsVistas.view(9348, 14_933)
end

defmodule BezgelorWorld.Cinematic.NorthernWildsDirectSurvivors do
  @moduledoc "The view of \"VISTA: Direct Survivors to Camp\" (`BezgelorWorld.Cinematic.NorthernWildsVistas`)."
  use BezgelorWorld.Cinematic

  @impl true
  def build(_viewer), do: BezgelorWorld.Cinematic.NorthernWildsVistas.view(9351, 9_633)
end

defmodule BezgelorWorld.Cinematic.NorthernWildsSniperSupport do
  @moduledoc "The view of \"SURVEILLANCE: Sniper Support\" (`BezgelorWorld.Cinematic.NorthernWildsVistas`)."
  use BezgelorWorld.Cinematic

  @impl true
  def build(_viewer), do: BezgelorWorld.Cinematic.NorthernWildsVistas.view(9354, 13_300)
end

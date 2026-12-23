defmodule BezgelorWorld.Cinematic.NorthernWildsDeparture do
  @moduledoc """
  The two Dominion ships of Camp Icefury take off with the stolen controls and leave the Northern Wilds. Played when the
  player uses the Ship Controls for "More Important Than Revenge" (3963), before the ship sets them down in Algoroc
  (`BezgelorWorld.Scripts.NorthernWildsCinematics`). Retail: https://www.youtube.com/watch?v=QScgJtxNp0M&t=2815s

  No capture holds it; it is put together from the client data and that video:

    * the camera is Spline2 3860, one shot of 26.433 s that looks down on the camp and follows the ships into the sky;
    * the ships are "Icestalker Cruiser - Flavor - Q3963" (20990 and 20991), at the places where the
      captures have their like standing (13016 and 13082; the server puts one small fighter in the camp instead). Each
      flies its own Spline2, 4050 and 4086, which start there. In the video both leave 9 s into the scene, to 0.1 s;
    * the ships' take-off animation (VisualEffect 460, "AP_State1_State2" and what follows it) and the rings under
      their engines (8751 and 8752, made for these two models) start with the flight;
    * the sound is 7647 ("Cinematic_Imperium_Transport"), with 21853 muting the game's audio, as in
      `BezgelorWorld.Cinematic.NorthernWildsEmpoweredTower`.

  Guessed: the fades, that sound (by its name; no recording names it), and that the animation starts with the flight.
  """
  use BezgelorWorld.Cinematic

  alias BezgelorProtocol.Packets.World

  @camera 3860
  # {creature, where it stands, its heading, its flight (Spline2), its engine rings}
  @ships [
    {20_990, {4528.94, -691.25, -5148.38}, 0.785398, 4050, 8751},
    {20_991, {4548.01, -690.68, -5204.67}, 2.22704, 4086, 8752}
  ]
  @take_off 9_000

  @take_off_animation 460
  @sound 7647
  @mute_game_audio 21_853
  @duration 26_433

  @doc "How long the scene is (ms)."
  def duration_ms, do: @duration

  @impl true
  def build(viewer) do
    new(id: 0, duration: @duration, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, 1500, 0, 1500))
    |> end_transition(transition(@duration - 1000, 0x0, 0, 1000, 0, 1000))
    |> add_ships()
    |> add_spline_shots([{@camera, 0}])
    |> add_keyframes([
      visual_effect(@mute_game_audio, viewer.guid),
      visual_effect(@sound, viewer.guid, duration: @duration, remove_on_camera_end: true)
    ])
  end

  defp add_ships(c) do
    Enum.reduce(@ships, c, fn {creature, position, heading, path, rings}, c ->
      ship = actor(creature, 0x6, heading, position)

      flight = %World.ServerCinematicActorSpline{
        delay: @take_off,
        unit_id: ship.unit_id,
        spline_id: path,
        # (the time comes from the nodes)
        spline_speed: -1.0,
        spline_mode: 0,
        use_rotation: true
      }

      add_actor(c, %{ship | extra: [flight]}, [
        visual_effect(@take_off_animation, 0, delay: @take_off),
        visual_effect(rings, 0, delay: @take_off)
      ])
    end)
  end
end

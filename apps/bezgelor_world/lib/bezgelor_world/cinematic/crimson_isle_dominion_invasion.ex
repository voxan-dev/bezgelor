defmodule BezgelorWorld.Cinematic.CrimsonIsleDominionInvasion do
  @moduledoc """
  "GC008 - Dominion Invasion" (Crimson Isle): with the Exiles' anti-aircraft guns gone, the Dominion fleet comes in.
  Played when "Tactical Demolitions" (5604) is achieved (`BezgelorWorld.Scripts.CrimsonIsleCinematics`). Retail:
  https://www.youtube.com/watch?v=4UHJH34Y1OU&t=2120s

  No capture holds it; it is put together from the client data and that video:

    * the fleet is Creature2 33566, "GC008 - Dominion Invasion - Ships", whose sequence "Cinematic_Misc_01"
      (VisualEffect 11096) is the scene, 15 s in one shot;
    * the camera is Spline2 9894 (14.967 s). Its first node is the scene's origin, where the ships' actor stands;
    * the subtitles are the texts 578425 to 578428, at the times the video shows them. The voices are the
      VisualEffects 30478 to 30480; the client has none for the fourth line.
  """
  use BezgelorWorld.Cinematic

  @ships 33_566
  @origin {-7856.595, -941.2163, -1357.637}
  @whole_scene 11_096

  @shots [{9894, 0}]
  @duration 15_000

  @impl true
  def build(viewer) do
    new(id: 8, duration: @duration, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, 1000, 0, 1500))
    |> end_transition(transition(13_600, 0x0, 0, 700, 0, 1000))
    |> add_actor(actor(@ships, 0x6, :math.pi(), @origin), [visual_effect(@whole_scene)])
    |> add_text(578_425, 1800, 3750)
    |> add_text(578_426, 3800, 6500)
    |> add_text(578_427, 6700, 10_300)
    |> add_text(578_428, 10_500, 13_500)
    |> add_spline_shots(@shots)
    |> add_keyframes([
      visual_effect(30_478, viewer.guid, delay: 1800),
      visual_effect(30_479, viewer.guid, delay: 3800),
      visual_effect(30_480, viewer.guid, delay: 6700)
    ])
  end
end

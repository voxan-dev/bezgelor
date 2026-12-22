defmodule BezgelorWorld.Cinematic.CrimsonIsleEldanAnnihilator do
  @moduledoc """
  "GC009 - Eldan Annihilator" (Crimson Isle): the transport ship leaves the island while the Eldan weapon destroys
  it. Played when the player launches the ship for "Last Resistance" (5594), before the ship sets them down in
  Deradune (`BezgelorWorld.Scripts.CrimsonIsleCinematics`). Retail:
  https://www.youtube.com/watch?v=4UHJH34Y1OU&t=2594s

  No capture holds it; it is put together from the client data and that video:

    * five actors named GC009 stand at one place, the one the captures give the first two in the world: the weapon
      (33901, bound to the map prop 1570958 as there), the ship (33913), and the effects (50986), the impacts (58357)
      and the crowd's rig (58358). VisualEffect 11096 plays the sequence "Cinematic_Misc_01" of each, 25.167 s;
    * the rig 58358 has the cameras 7 to 10 (camera ids of its model), one for each of its next four sequences: the
      cuts at 7.033 s, 11.5 s and 16.633 s;
    * the rig's attachments 21 to 24 and 68 to 72 are nine places that run with it. The "GC009 - Crowd - Human Male
      Military" (34024) are the soldiers seen running in the third shot, one on each;
    * the subtitles are the texts 578436 to 578438, at the times the video shows them; VisualEffect 30481 is the
      voice of all three and 23140 the sound.

  Guessed: which attachment holds which soldier, their running animation (VisualEffect 45854, the sequence
  "Default_Run"), and the fades.
  """
  use BezgelorWorld.Cinematic

  alias BezgelorProtocol.Packets.World

  @origin {-7856.595, -941.2163, -1357.637}
  @weapon 33_901
  @weapon_prop 1_570_958
  @ship 33_913
  @effects 50_986
  @impacts 58_357
  @rig 58_358
  @soldier 34_024

  @whole_scene 11_096
  @run 45_854
  @voice 30_481
  @sound 23_140

  @cameras [{7, 0}, {8, 7033}, {9, 11_500}, {10, 16_633}]
  @crowd [21, 22, 23, 24, 68, 69, 70, 71, 72]
  @duration 25_167

  @doc "How long the scene is (ms)."
  def duration_ms, do: @duration

  @impl true
  def build(viewer) do
    rig = scene_actor(@rig)

    new(id: 9, duration: @duration, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, 1000, 0, 1500))
    |> end_transition(transition(@duration - 1000, 0x0, 0, 1000, 0, 1000))
    |> add_actor(actor(@weapon, 0x6, nil, @origin, prop: @weapon_prop), scene())
    |> add_actor(scene_actor(@ship), scene())
    |> add_actor(scene_actor(@effects), scene())
    |> add_actor(scene_actor(@impacts), scene())
    |> add_actor(rig, scene())
    |> add_crowd(rig)
    |> add_text(578_436, 9400, 15_450)
    |> add_text(578_437, 15_700, 18_350)
    |> add_text(578_438, 18_400, 25_000)
    |> add_camera(camera(rig))
    |> add_keyframes([
      visual_effect(@sound, viewer.guid),
      visual_effect(@voice, viewer.guid, delay: 9400)
    ])
  end

  defp scene_actor(creature), do: actor(creature, 0x6, :math.pi(), @origin)
  defp scene, do: [visual_effect(@whole_scene)]

  defp add_crowd(c, rig) do
    Enum.reduce(@crowd, c, fn attachment, c ->
      soldier = actor(@soldier, 0x6, 0.0, @origin)

      ride = %World.ServerCinematicPlatformAdd{
        delay: 0,
        actor_unit_id: soldier.unit_id,
        platform_unit_id: rig.unit_id,
        attachment_id: attachment
      }

      add_actor(c, %{soldier | extra: [ride]}, [visual_effect(@run)])
    end)
  end

  defp camera(rig) do
    [{first, 0} | cuts] = @cameras

    Enum.reduce(cuts, actor_camera(rig, first, 0, true, 0), fn {id, at}, camera ->
      camera |> camera_attach(rig, at, id) |> camera_transition(at, 0, 0, 0, 0)
    end)
  end
end

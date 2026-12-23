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
      voice of all three. The music is 23578 ("Play_GC009_Eldan_Annihilator_Music") and the sounds are 23140, with
      21853 muting the game's audio, as in `BezgelorWorld.Cinematic.CrimsonIsleOnCreate`;
    * the weapon's cables are the map prop 2509135, which has the same sequences; 34156, "Generic Unit - Cinematic
      Active Prop Controller 1", plays them;
    * the weapon fires from its eyes three times, at the times the video shows. No model of the scene has the beams.
      The client's red "Destroyer_Laser" is made for eyes at the attachments 63 and 64, which this weapon has: the
      beams are the Spell4ClientMissiles 3444 and 3445 (2.2 s, from 63 and from 64), the fire at the eyes the
      VisualEffects 12184 and 12182 (2 s; particles only, no beam).

  A beam needs a unit to end at. The eyes turn while they fire, and `@salvos` has where they look in the middle of
  each salvo, computed from the bones of the model's sequence: down at the ground twice, then level past the camera.
  The prop stands unrotated, so an offset in the model is the same offset in the world. An actor without a model
  (53781, as in `BezgelorWorld.Cinematic.OpeningDoorsGenesis`) stands at each. The beams start at the moving eyes and
  end at a fixed place, where in the video the end moves too.

  Guessed: that those beams are the ones retail used and where they end, which attachment holds which soldier, their
  running animation (VisualEffect 45854, the sequence "Default_Run"), and the fades.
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
  @music 23_578
  @sounds 23_140
  @mute_game_audio 21_853
  @cables_controller 34_156
  @cables_prop 2_509_135
  @eye_fire [12_184, 12_182]
  @beam_end 53_781
  @beam_ms 2200
  # {when, [{beam, where it ends, from @origin}]}
  @salvos [
    {11_250, [{3444, {-64.5, 0.0, 63.6}}, {3445, {-65.0, 0.0, 71.9}}]},
    {16_750, [{3444, {-31.5, 0.0, 13.9}}, {3445, {-31.3, 0.0, 21.1}}]},
    {23_950, [{3444, {141.3, 71.2, -84.5}}, {3445, {146.5, 71.7, -67.0}}]}
  ]

  @cameras [{7, 0}, {8, 7033}, {9, 11_500}, {10, 16_633}]
  @crowd [21, 22, 23, 24, 68, 69, 70, 71, 72]
  @duration 25_167

  @doc "How long the scene is (ms)."
  def duration_ms, do: @duration

  @impl true
  def build(viewer) do
    weapon = actor(@weapon, 0x6, nil, @origin, prop: @weapon_prop)
    rig = scene_actor(@rig)

    new(id: 9, duration: @duration, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, 1000, 0, 1500))
    |> end_transition(transition(@duration - 1000, 0x0, 0, 1000, 0, 1000))
    |> add_actor(weapon, scene() ++ eye_fire())
    |> add_beams(weapon)
    |> add_actor(actor(@cables_controller, 0x6, nil, @origin, prop: @cables_prop), scene())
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
      visual_effect(@mute_game_audio, viewer.guid),
      visual_effect(@music, viewer.guid),
      visual_effect(@sounds, viewer.guid),
      visual_effect(@voice, viewer.guid, delay: 9400)
    ])
  end

  defp scene_actor(creature), do: actor(creature, 0x6, :math.pi(), @origin)
  defp scene, do: [visual_effect(@whole_scene)]

  defp eye_fire do
    for {at, _} <- @salvos, effect <- @eye_fire, do: visual_effect(effect, 0, delay: at)
  end

  defp add_beams(c, weapon) do
    {x, y, z} = @origin

    for {at, beams} <- @salvos, {missile, {dx, dy, dz}} <- beams, reduce: c do
      c ->
        target = actor(@beam_end, 0x2, nil, {x + dx, y + dy, z + dz})
        beam = next_id()

        c
        |> add_actor(target)
        |> add_keyframes([
          %World.ServerCinematicMissileActorAdd{
            delay: at,
            missile_actor_unit_id: beam,
            from_unit_id: weapon.unit_id,
            to_unit_id: target.unit_id,
            spell4_client_missile_id: missile
          },
          %World.ServerCinematicMissileActorRemove{
            delay: min(at + @beam_ms, @duration),
            missile_actor_unit_id: beam
          }
        ])
    end
  end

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

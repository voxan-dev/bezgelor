defmodule BezgelorWorld.Cinematic.DungeonFinale do
  @moduledoc """
  The film of `BezgelorWorld.Scripts.DungeonFinale`, 7.5 s in three shots: the boss over the five who fight it, along the
  five in their armour, and the boss falling before them, until they turn to the camera and cheer. One module for each
  dungeon plays it with that dungeon's stage and music.

  It has cameras and sound only, made as `BezgelorWorld.Cinematic.DieGrauenLettering` is: the zone's units are shown, and
  the viewer is hidden.
  """
  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic
  alias BezgelorWorld.Scripts.DungeonFinale, as: Script

  @duration 7_500
  @fade 250

  # "Play_Level_Up_Rock", once the boss is down.
  @victory 30_091
  @victory_at 4_900

  @doc "How long it is (ms)."
  def duration_ms, do: @duration

  @doc """
  The shots, `{at, {place, velocity}, {looks at, velocity}}`, all `{right, up, ahead}` of the boss as the fighters look at
  it (m, and m/s).
  """
  def shots(%{reach: reach, height: height} = stage) do
    # Far enough for the boss to fill the picture from top to bottom (30 degrees high).
    back = max(reach + 14.0, 1.6 * height)

    [
      # over the fighters' shoulders, closing in
      {0, {{5.0, 2.6, -back}, {-0.4, 0.0, 1.2}}, {{0.0, 0.45 * height, 0.0}, {0.0, 0.0, 0.0}}},
      # along the five, from beside the boss
      {2_300, {{-9.0, 1.8, -reach - 1.0}, {0.9, 0.0, 0.0}},
       {{1.2, 1.3, -reach - 4.2}, {0.5, 0.0, 0.0}}},
      # it falls, and they turn round
      {4_200, {last_place(stage), {0.0, 0.25, -0.5}},
       {{0.0, 0.36 * height, 0.0}, {0.0, -0.05 * height, 0.0}}}
    ]
  end

  @doc "Where the camera is as the last shot begins, `{right, up, ahead}` of the boss."
  def last_place(%{reach: reach, height: height}),
    do: {7.0, 2.4, -0.9 * max(reach + 14.0, 1.6 * height)}

  @doc "The film on `stage`."
  def film(viewer, stage, music) do
    scene =
      Cinematic.new(duration: @duration, flags: 0x7, cancel: 2)
      |> Cinematic.start_transition(Cinematic.transition(0, 0x1, 2, @fade, 0, @fade))
      |> Cinematic.end_transition(
        Cinematic.transition(@duration - @fade, 0x0, 0, @fade, 0, @fade)
      )
      |> Cinematic.add_keyframes([
        %World.ServerCinematicActorVisibility{delay: 1, unit_id: viewer.guid, hide: true},
        %World.ServerCinematicActorVisibility{delay: 1, unit_id: 0, hide: false},
        effect(music, viewer, 0),
        effect(@victory, viewer, @victory_at)
      ])

    Enum.reduce(shots(stage), scene, fn {at, {place, velocity}, {looks_at, target_velocity}},
                                        scene ->
      Cinematic.add_camera(
        scene,
        Cinematic.camera_transition(
          [
            %World.ServerCinematicCameraPosVel{
              delay: at,
              position: Script.place(stage, place),
              velocity: Script.turned(stage, velocity)
            },
            %World.ServerCinematicCameraPosVel{
              delay: at,
              position: Script.place(stage, looks_at),
              velocity: Script.turned(stage, target_velocity),
              target: true
            }
          ],
          at,
          0,
          0,
          0,
          0
        )
      )
    end)
  end

  defp effect(id, viewer, at),
    do:
      Cinematic.visual_effect(id, viewer.guid,
        delay: at,
        duration: @duration - at,
        remove_on_camera_end: true
      )
end

# The music is each dungeon's own where the client has one, else another fight's (the SoundEvent's name).
for {name, world, music} <- [
      # "Play_Metal_Maw_Battle_Loop"
      {ProtogamesAcademy, 3173, 15_157},
      # "Play_Stormtalon_Final_Boss_Battle_Loop"
      {StormtalonsLair, 382, 22_420},
      # "Play_WorldStory2_OsunBattle_Music_Loop"
      {RuinsOfKelVoreth, 1336, 49_102},
      # "Play_Skullcano_Mordechi_Redmoon_Battle_Loop_EDIT"
      {Skullcano, 1263, 21_468},
      # "Play_AugmentorAttunement_Boss_Loop"
      {SanctuaryOfTheSwordmaiden, 1271, 47_383},
      # "Play_RMT_ClubBossMusic_Levels"
      {UltimateProtogames, 2980, 51_352},
      # "Play_ColdbloodCitadel_ElementalBoss_Music"
      {ColdbloodCitadel, 3522, 51_544}
    ] do
  defmodule Module.concat(BezgelorWorld.Cinematic.DungeonFinale, name) do
    @moduledoc "`BezgelorWorld.Cinematic.DungeonFinale` in world #{world}."
    use BezgelorWorld.Cinematic

    alias BezgelorWorld.Cinematic.DungeonFinale
    alias BezgelorWorld.Scripts.DungeonFinale, as: Script

    @world world
    @music music

    def duration_ms, do: DungeonFinale.duration_ms()
    def last_place, do: DungeonFinale.last_place(Script.stage(@world))

    @impl true
    def build(viewer), do: DungeonFinale.film(viewer, Script.stage(@world), @music)
  end
end

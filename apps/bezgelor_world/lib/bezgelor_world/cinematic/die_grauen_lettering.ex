defmodule BezgelorWorld.Cinematic.DieGrauenLettering do
  @moduledoc """
  The film of `BezgelorWorld.Scripts.DieGrauenLettering`: along the front rank with every race and sex in it, their run
  towards the camera, over the letters as they fill, and up until both words are in the picture, which then turns black
  and white and stays so to the end ("die Grauen", the grey ones).

  It has cameras, sound and the sky only. A cinematic hides the world's units; this one shows them again, since the figures are
  the zone's own, and hides the viewer, who stands among the letters (`BezgelorWorld.Cinematic.ChuaLettering`).

  A camera is a place and a point it looks at, each with a velocity in metres per second from the shot's start on
  (WildStar64.exe `0x1405d4c51`).
  """
  use BezgelorWorld.Cinematic

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Scripts.DieGrauenLettering, as: Script

  @duration 34_000

  # "Play_Grimvault_Zone_Theme", and "Gong" as the colour goes.
  @music 31_635
  @gong 16_494

  # A sky of the client's cinematics (WorldSky 786, Cinematics_HalonRing_BW.sky) whose colour grade has no saturation;
  # it blends in over 1 s and goes with the camera.
  @black_and_white 46_412
  @black_and_white_at 27_500

  # `{at, {place, velocity}, {looks at, velocity}}`, all `{right, up, front}` from the middle of the words.
  @shots [
    # along the front rank, as the salute runs through it
    {0, {{-14.5, 1.8, -20.6}, {2.95, 0.0, 0.0}}, {{-12.5, 1.2, -24.75}, {2.95, 0.0, 0.0}}},
    # they run towards the camera
    {9_000, {{0.0, 1.4, 17.0}, {0.0, 0.3, 0.3}}, {{0.0, 1.2, -10.0}, {0.0, 0.0, 0.0}}},
    # over the letters as they fill
    {14_500, {{-30.0, 6.0, 17.0}, {5.0, 0.4, 0.0}}, {{-20.0, 0.5, 1.0}, {5.0, 0.0, 0.0}}},
    # up, until both words are in the picture
    {19_500, {{0.0, 20.0, 24.0}, {0.0, 4.5, 1.2}}, {{0.0, 0.0, 1.0}, {0.0, 0.0, -0.2}}},
    # and from there on (26.5 s) only slowly
    {26_500, {{0.0, 51.5, 32.4}, {0.0, 0.4, 0.1}}, {{0.0, 0.0, -0.4}, {0.0, 0.0, 0.0}}}
  ]

  @doc "How long it is (ms)."
  def duration_ms, do: @duration

  @doc "When the colour goes (ms)."
  def black_and_white_at, do: @black_and_white_at

  @impl true
  def build(viewer) do
    film(viewer, Script.stage().center, @duration, @shots, [
      {@music, 0},
      {@gong, @black_and_white_at},
      {@black_and_white, @black_and_white_at}
    ])
  end

  @doc """
  A film of the zone as it is, without the viewer: `shots` as `{at, {place, velocity}, {looks at, velocity}}`, each
  `{right, up, front}` from `center` with the camera looking along +Z, and `effects` as `{visual effect, from}` or
  `{visual effect, from, to}`, on the viewer until then or until the film ends.
  """
  def film(viewer, center, duration, shots, effects) do
    scene =
      new(duration: duration, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 1000, 0, 1000))
      |> end_transition(transition(duration - 1000, 0x0, 0, 1000, 0, 1000))
      |> add_keyframes([
        %World.ServerCinematicActorVisibility{delay: 1, unit_id: viewer.guid, hide: true},
        %World.ServerCinematicActorVisibility{delay: 1, unit_id: 0, hide: false}
        | for effect <- effects do
            {id, at, until} = lasting(effect, duration)

            visual_effect(id, viewer.guid,
              delay: at,
              duration: until - at,
              remove_on_camera_end: true
            )
          end
      ])

    Enum.reduce(shots, scene, &add_camera(&2, shot(&1, center)))
  end

  defp lasting({id, at}, duration), do: {id, at, duration}
  defp lasting({_id, _at, _until} = effect, _duration), do: effect

  defp shot({at, {place, velocity}, {looks_at, target_velocity}}, center) do
    [
      %World.ServerCinematicCameraPosVel{
        delay: at,
        position: point(place, center),
        velocity: turned(velocity)
      },
      %World.ServerCinematicCameraPosVel{
        delay: at,
        position: point(looks_at, center),
        velocity: turned(target_velocity),
        target: true
      }
    ]
    |> camera_transition(at, 0, 0, 0, 0)
  end

  defp point(from_middle, {x, y, z}) do
    {dx, dy, dz} = turned(from_middle)
    {x + dx, y + dy, z + dz}
  end

  # The camera looks along +Z: right is -X, the front is -Z.
  defp turned({right, up, front}), do: {-right, up, -front}
end

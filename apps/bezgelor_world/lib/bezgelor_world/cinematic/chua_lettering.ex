defmodule BezgelorWorld.Cinematic.ChuaLettering do
  @moduledoc """
  The film of `BezgelorWorld.Scripts.ChuaLettering`: the Chuas' line-up, their walk, the first ones lying down, and the
  finished word from above.

  It has cameras and sound only. A cinematic hides the world's units; this one shows them again, since the Chuas are the
  zone's own, and hides the viewer, who stands in the middle of the word (as in the last shot of an expedition's arrival:
  a unit hidden by its guid stays hidden when the world is shown).

  A camera is a place and a point it looks at, each with a velocity in metres per second from the shot's start on
  (WildStar64.exe `0x1405d4c51`).
  """
  use BezgelorWorld.Cinematic

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Scripts.ChuaLettering, as: Script

  @duration 30_000

  # "Play_Funky_Buff_Music", 23 s long, from when they set off, and "Play_gc037_Elderoot_Chua_Laughter" at the end.
  @music 42_526
  @music_at 5_000
  @music_ms 23_000
  @laughter 36_776
  @laughter_at 25_000

  # `{at, {place, velocity}, {looks at, velocity}}`, all `{right, up, front}` from the middle of the word.
  @shots [
    # along the front rank
    {0, {{-11.0, 1.5, -3.5}, {3.6, 0.0, 0.0}}, {{-9.5, 0.8, -8.0}, {3.6, 0.0, 0.0}}},
    # they come towards the camera
    {5_000, {{0.0, 1.3, 9.0}, {0.0, 0.25, 0.4}}, {{0.0, 0.7, -6.0}, {0.0, 0.0, 0.0}}},
    # over the first letters as they lie down
    {10_500, {{-15.0, 4.5, 9.0}, {1.3, 0.0, 0.0}}, {{-9.0, 0.3, 0.0}, {1.3, 0.0, 0.0}}},
    # up, until the whole word is in the picture
    {16_000, {{0.0, 9.0, 13.0}, {0.0, 1.5, -0.3}}, {{0.0, 0.3, 0.4}, {0.0, 0.0, 0.0}}}
  ]

  @doc "How long it is (ms)."
  def duration_ms, do: @duration

  @impl true
  def build(viewer) do
    scene =
      new(duration: @duration, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 1000, 0, 1000))
      |> end_transition(transition(@duration - 1000, 0x0, 0, 1000, 0, 1000))
      |> add_keyframes([
        %World.ServerCinematicActorVisibility{delay: 1, unit_id: viewer.guid, hide: true},
        %World.ServerCinematicActorVisibility{delay: 1, unit_id: 0, hide: false},
        sound(@music, viewer, @music_at, @music_ms),
        sound(@laughter, viewer, @laughter_at, @duration - @laughter_at)
      ])

    Enum.reduce(@shots, scene, &add_camera(&2, shot(&1)))
  end

  defp sound(effect, viewer, at, ms),
    do: visual_effect(effect, viewer.guid, delay: at, duration: ms, remove_on_camera_end: true)

  defp shot({at, {place, velocity}, {looks_at, target_velocity}}) do
    [
      %World.ServerCinematicCameraPosVel{delay: at, position: point(place), velocity: velocity},
      %World.ServerCinematicCameraPosVel{
        delay: at,
        position: point(looks_at),
        velocity: target_velocity,
        target: true
      }
    ]
    |> camera_transition(at, 0, 0, 0, 0)
  end

  defp point({right, up, front}) do
    {x, y, z} = Script.center()
    {x + right, y + up, z + front}
  end
end

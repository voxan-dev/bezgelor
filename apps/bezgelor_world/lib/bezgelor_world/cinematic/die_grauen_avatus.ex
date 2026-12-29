defmodule BezgelorWorld.Cinematic.DieGrauenAvatus do
  @moduledoc """
  The film of `BezgelorWorld.Scripts.DieGrauenAvatus`: Avatus behind the line-up, along the front rank, the run towards the
  camera, over the letters as they fill, the lights going on letter by letter, Avatus laughing over them, and the words from
  high above. There the picture turns black and white, and at last the room goes dark and only the words shine.

  Made as `BezgelorWorld.Cinematic.DieGrauenLettering` is.
  """
  use BezgelorWorld.Cinematic

  alias BezgelorWorld.Cinematic.DieGrauenLettering
  alias BezgelorWorld.Scripts.DieGrauenAvatus, as: Script

  @duration 45_000

  # "Play_Avatus_Boss_Battle", "Play_Cinematic_GC088_Avatus_Laugh", and "Gong" as the colour goes and as the room does.
  @music 39_329
  @laughter 42_695
  @laughter_at 30_000
  @gong 16_494

  # Two skies without colour: WorldSky 790 (Cinematic_Adventure_SpaceTravel_Black.sky, that of Western Grimvault's show with
  # a third of its light), and 661 (Cinematics_Exolab_Camera_Monochromatic.sky), whose sun is black.
  @black_and_white 46_494
  @black_and_white_at 35_500
  @dark 38_084
  @dark_at 40_000

  # `{at, {place, velocity}, {looks at, velocity}}`, all `{right, up, front}` from the middle of the words. Avatus floats at
  # front -42, from about 8 to 35 m over the floor.
  @shots [
    # Avatus over the line-up
    {0, {{-3.0, 2.0, 28.0}, {1.0, 0.0, -0.6}}, {{0.0, 17.0, -42.0}, {0.0, 0.0, 0.0}}},
    # along the front rank, as the salute runs through it
    {3_500, {{-14.5, 1.8, -3.85}, {2.95, 0.0, 0.0}}, {{-12.5, 1.2, -8.0}, {2.95, 0.0, 0.0}}},
    # they run towards the camera, away from him
    {12_500, {{0.0, 1.6, 27.0}, {0.0, 0.3, 0.3}}, {{0.0, 10.0, -42.0}, {0.0, 0.0, 0.0}}},
    # over the letters as they fill
    {17_000, {{-32.0, 7.0, 24.0}, {5.0, 0.4, 0.0}}, {{-21.0, 0.5, 2.0}, {5.0, 0.0, 0.0}}},
    # the lights go on, letter by letter
    {23_000, {{-18.0, 52.0, 46.0}, {3.0, 1.0, 0.0}}, {{-2.0, 0.0, 0.0}, {0.34, 0.0, 0.0}}},
    # Avatus over the shining words
    {29_000, {{0.0, 22.0, 66.0}, {0.0, 0.8, -0.8}}, {{0.0, 13.0, -42.0}, {0.0, 0.0, 0.0}}},
    # and the words from high above, to the end
    {34_000, {{0.0, 64.0, 30.0}, {0.0, 0.3, 0.0}}, {{0.0, 0.0, -1.5}, {0.0, 0.0, 0.0}}}
  ]

  @doc "How long it is (ms)."
  def duration_ms, do: @duration

  @doc "When Avatus laughs (ms)."
  def laughter_at, do: @laughter_at

  @doc "When the colour goes (ms)."
  def black_and_white_at, do: @black_and_white_at

  @doc "When the room goes dark (ms)."
  def dark_at, do: @dark_at

  @doc "The shots, as `BezgelorWorld.Cinematic.DieGrauenLettering.film/5` takes them."
  def shots, do: @shots

  @impl true
  def build(viewer) do
    DieGrauenLettering.film(viewer, Script.stage().center, @duration, @shots, [
      {@music, 0},
      {@laughter, @laughter_at},
      {@gong, @black_and_white_at},
      {@black_and_white, @black_and_white_at, @dark_at},
      {@gong, @dark_at},
      {@dark, @dark_at}
    ])
  end
end

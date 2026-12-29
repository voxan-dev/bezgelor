defmodule BezgelorWorld.Cinematic.DieGrauenAvatus do
  @moduledoc """
  The film of `BezgelorWorld.Scripts.DieGrauenAvatus`: Avatus behind the line-up, along the front rank, the run towards the
  camera, over the letters as they fill, the words from above, and up until Avatus is in the picture behind them; then it
  turns black and white and stays so to the end.

  Made as `BezgelorWorld.Cinematic.DieGrauenLettering` is.
  """
  use BezgelorWorld.Cinematic

  alias BezgelorWorld.Cinematic.DieGrauenLettering
  alias BezgelorWorld.Scripts.DieGrauenAvatus, as: Script

  @duration 42_000

  # "Play_Avatus_Boss_Battle", "Play_Cinematic_GC088_Avatus_Laugh", and "Gong" as the colour goes.
  @music 39_329
  @laughter 42_695
  @laughter_at 33_500
  @gong 16_494

  # The sky without colour, as in Western Grimvault.
  @black_and_white 46_412
  @black_and_white_at 35_500

  # `{at, {place, velocity}, {looks at, velocity}}`, all `{right, up, front}` from the middle of the words. Avatus stands at
  # front -42 and is 27 m high.
  @shots [
    # Avatus over the line-up
    {0, {{-3.0, 2.0, 18.0}, {1.0, 0.0, -0.6}}, {{0.0, 11.5, -42.0}, {0.0, 0.0, 0.0}}},
    # along the front rank, as the salute runs through it
    {3_500, {{-14.5, 1.8, -3.85}, {2.95, 0.0, 0.0}}, {{-12.5, 1.2, -8.0}, {2.95, 0.0, 0.0}}},
    # they run towards the camera, away from him
    {12_500, {{0.0, 1.6, 27.0}, {0.0, 0.3, 0.3}}, {{0.0, 7.0, -42.0}, {0.0, 0.0, 0.0}}},
    # over the letters as they fill
    {17_000, {{-32.0, 7.0, 24.0}, {5.0, 0.4, 0.0}}, {{-21.0, 0.5, 2.0}, {5.0, 0.0, 0.0}}},
    # the words from above
    {23_000, {{0.0, 60.0, 38.0}, {0.0, 2.0, 1.0}}, {{0.0, 0.0, 0.0}, {0.0, 0.0, 0.0}}},
    # up and back (29 to 34 s), until Avatus is over them
    {29_000, {{0.0, 72.0, 44.0}, {0.0, 7.9, 3.4}}, {{0.0, 0.0, 0.0}, {0.0, 0.6, -3.6}}},
    # and on only slowly, from high above to the end
    {34_000, {{0.0, 111.5, 61.0}, {0.0, 0.3, -0.3}}, {{0.0, 3.0, -18.0}, {0.0, 0.0, 0.0}}}
  ]

  @doc "How long it is (ms)."
  def duration_ms, do: @duration

  @doc "When Avatus laughs (ms)."
  def laughter_at, do: @laughter_at

  @doc "When the colour goes (ms)."
  def black_and_white_at, do: @black_and_white_at

  @impl true
  def build(viewer) do
    DieGrauenLettering.film(viewer, Script.stage().center, @duration, @shots, [
      {@music, 0},
      {@laughter, @laughter_at},
      {@gong, @black_and_white_at},
      {@black_and_white, @black_and_white_at}
    ])
  end
end

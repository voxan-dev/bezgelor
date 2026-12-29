defmodule BezgelorWorld.Cinematic.DieGrauenIce do
  @moduledoc """
  The film of `BezgelorWorld.Scripts.DieGrauenIce`: the two Avalanches behind the line-up, along the front rank, the run towards
  the camera, over the letters as they fill, the lights going on letter by letter in the dusk, the Avalanches roaring over
  them, and the words from high above. There it turns black and white and dark, and only the words shine.

  Made as `BezgelorWorld.Cinematic.DieGrauenLettering` is.
  """
  use BezgelorWorld.Cinematic

  alias BezgelorWorld.Cinematic.DieGrauenLettering
  alias BezgelorWorld.Scripts.DieGrauenIce, as: Script

  @duration 45_000

  # "Play_ColdbloodCitadel_ElementalBoss_Music", and "Play_Gronyx_RockSlam_Impact".
  @music 51_544
  @shout 42_468
  @shout_at 30_000

  # WorldSky 505 (Dungeon_Datascape_BW_Corrupt_Dark.sky), from the shot of the lights on.
  @dusk 33_248
  @dusk_at 23_000

  # "Gong", as the colour goes.
  @gong 16_494

  # WorldSky 661 (Cinematics_Exolab_Camera_Monochromatic.sky): without colour, and its sun is black.
  @black_and_white 38_084
  @black_and_white_at 36_000

  # `{at, {place, velocity}, {looks at, velocity}}`, all `{right, up, front}` from the middle of the words.
  @shots [
    # the Avalanches over the line-up
    {0, {{-3.0, 3.0, 28.0}, {1.0, 0.0, -0.6}}, {{0.0, 9.0, -31.0}, {0.0, 0.0, 0.0}}},
    # along the front rank, as the salute runs through it
    {3_500, {{-14.5, 1.8, -3.85}, {2.95, 0.0, 0.0}}, {{-12.5, 1.2, -8.0}, {2.95, 0.0, 0.0}}},
    # they run towards the camera, away from the Avalanches
    {12_500, {{0.0, 3.0, 27.0}, {0.0, 0.3, 0.3}}, {{0.0, 8.0, -31.0}, {0.0, 0.0, 0.0}}},
    # over the letters as they fill
    {17_000, {{-32.0, 7.0, 24.0}, {5.0, 0.4, 0.0}}, {{-21.0, 0.5, 2.0}, {5.0, 0.0, 0.0}}},
    # the lights go on, letter by letter
    {23_000, {{-18.0, 52.0, 46.0}, {3.0, 1.0, 0.0}}, {{-2.0, 0.0, 0.0}, {0.34, 0.0, 0.0}}},
    # the Avalanches over the shining words
    {29_000, {{0.0, 22.0, 60.0}, {0.0, 0.8, -0.8}}, {{0.0, 5.0, -31.0}, {0.0, 0.0, 0.0}}},
    # and the words from high above, to the end
    {34_000, {{0.0, 64.0, 30.0}, {0.0, 0.3, 0.0}}, {{0.0, 0.0, -1.5}, {0.0, 0.0, 0.0}}}
  ]

  @doc "How long it is (ms)."
  def duration_ms, do: @duration

  @doc "When the onlookers call out over the words (ms)."
  def shout_at, do: @shout_at

  @doc "When the colour goes (ms)."
  def black_and_white_at, do: @black_and_white_at

  @doc "The shots, as `BezgelorWorld.Cinematic.DieGrauenLettering.film/5` takes them."
  def shots, do: @shots

  @impl true
  def build(viewer) do
    DieGrauenLettering.film(viewer, Script.stage().center, @duration, @shots, [
      {@music, 0},
      {@shout, 1_000},
      {@dusk, @dusk_at, @black_and_white_at},
      {@shout, @shout_at},
      {@gong, @black_and_white_at},
      {@black_and_white, @black_and_white_at}
    ])
  end
end

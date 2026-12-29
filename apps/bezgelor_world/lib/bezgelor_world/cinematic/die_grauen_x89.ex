defmodule BezgelorWorld.Cinematic.DieGrauenX89 do
  @moduledoc """
  The film of `BezgelorWorld.Scripts.DieGrauenX89`: X-89 behind the line-up, along the front rank, the run towards the camera,
  over the letters as they fill, the lights going on letter by letter, X-89 roaring over them, and the words from high above.
  The room is as dark as in the fight, and at the end only the words shine, in black and white.

  Made as `BezgelorWorld.Cinematic.DieGrauenLettering` is.
  """
  use BezgelorWorld.Cinematic

  alias BezgelorWorld.Cinematic.DieGrauenLettering
  alias BezgelorWorld.Scripts.DieGrauenX89, as: Script

  @duration 45_000

  # "Play_The_Strain", and "Play_Gho_Bots_ExpX89_ResoundingShout_47279_Action_Stereo".
  @music 45_683
  @shout 38_632
  @shout_at 30_000

  # WorldSky 651 (Interior_GeneticArchive_Act1_BossDark.sky).
  @boss_dark 34_571

  # "Gong", as the colour goes.
  @gong 16_494

  # WorldSky 661 (Cinematics_Exolab_Camera_Monochromatic.sky): without colour, and its sun is black.
  @black_and_white 38_084
  @black_and_white_at 36_000

  # `{at, {place, velocity}, {looks at, velocity}}`, all `{right, up, front}` from the middle of the words.
  @shots [
    # X-89 over the line-up
    {0, {{-3.0, 2.0, 28.0}, {1.0, 0.0, -0.6}}, {{0.0, 12.0, -38.0}, {0.0, 0.0, 0.0}}},
    # along the front rank, as the salute runs through it
    {3_500, {{-14.5, 1.8, -3.85}, {2.95, 0.0, 0.0}}, {{-12.5, 1.2, -8.0}, {2.95, 0.0, 0.0}}},
    # they run towards the camera, away from X-89
    {12_500, {{0.0, 3.0, 27.0}, {0.0, 0.3, 0.3}}, {{0.0, 9.0, -38.0}, {0.0, 0.0, 0.0}}},
    # over the letters as they fill
    {17_000, {{-32.0, 7.0, 24.0}, {5.0, 0.4, 0.0}}, {{-21.0, 0.5, 2.0}, {5.0, 0.0, 0.0}}},
    # the lights go on, letter by letter
    {23_000, {{-18.0, 52.0, 46.0}, {3.0, 1.0, 0.0}}, {{-2.0, 0.0, 0.0}, {0.34, 0.0, 0.0}}},
    # X-89 over the shining words
    {29_000, {{0.0, 22.0, 62.0}, {0.0, 0.8, -0.8}}, {{0.0, 7.0, -38.0}, {0.0, 0.0, 0.0}}},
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
      {@boss_dark, 0, @black_and_white_at},
      {@shout, 1_000},
      {@shout, @shout_at},
      {@gong, @black_and_white_at},
      {@black_and_white, @black_and_white_at}
    ])
  end
end

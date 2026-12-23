defmodule BezgelorWorld.Cinematic.NorthernWildsSadiesDeath do
  @moduledoc """
  "GC174 - Sadie Death" (Northern Wilds): the rescue ship La Cucaracha answers the signal flares, takes off with Sadie
  Brightland and is shot down. Played when the last flare of "Contact with Thayd" (3673) burns
  (`BezgelorWorld.Scripts.NorthernWildsCinematics`). Retail: https://www.youtube.com/watch?v=QScgJtxNp0M&t=2222s

  No capture holds it; it is put together from the client data and that video:

    * thirteen actors named GC174 stand at one place: the cameras' model (70271), the ship, Sadie, the props, five
      settlers, Deadeye Brightland (70272 to 70280), two soldiers (70283, 70284) and the effects (71761). VisualEffect
      45237 plays the sequence 7832 of each, all 89.333 s of it;
    * the soldiers are the human settlers' models once more, in the Dominion's red armour (outfit group 11035, not
      11034) and with a rifle (Item2 display 21). One model plays both parts: a settler in the crowd up to 12.7 s (the
      woman 9.0 s), then below the ground, then a soldier from 34.1 s (she 42.2 s). So each soldier takes the settler's
      place at a cut in between;
    * the place is WorldLocation2 49637, which nothing else uses, turned nowhere. The crates, planks and bottles of the
      sniper's rock, props of the map, fall within 10 pixels of where the video shows them (37:55) from there;
    * the cameras' model has the camera ids 7 to 39 without 27, one for each of its next sequences, whose lengths give
      the cuts. The video cuts there;
    * the sound is 50826 ("GC174_SadiesDeath_FullMix": voices, music and all), with 21853 muting the game's audio, as in
      `BezgelorWorld.Cinematic.LevianBayStarCommStation`. The client has no subtitles for it, and the video shows none.

  Chosen here: which cut the soldiers come in at, 17.2 s. Guessed: the fades at the start and the end.
  """
  use BezgelorWorld.Cinematic

  @origin {4353.266, -747.386, -5594.562}
  @cameras_model 70_271
  @cast Enum.to_list(70_272..70_277) ++ [70_280, 71_761]
  # {the settler, the soldier who takes their place}
  @doubles [{70_278, 70_284}, {70_279, 70_283}]
  @soldiers_from 17_200

  @whole_scene 45_237
  @full_mix 50_826
  @mute_game_audio 21_853

  @cameras [
    {7, 0},
    {8, 3633},
    {9, 6033},
    {10, 10_867},
    {11, 17_200},
    {12, 19_733},
    {13, 21_700},
    {14, 24_433},
    {15, 26_100},
    {16, 28_733},
    {17, 30_733},
    {18, 35_167},
    {19, 37_100},
    {20, 40_133},
    {21, 41_067},
    {22, 41_800},
    {23, 42_500},
    {24, 43_033},
    {25, 44_067},
    {26, 46_867},
    {28, 47_767},
    {29, 50_167},
    {30, 51_200},
    {31, 54_367},
    {32, 56_533},
    {33, 57_933},
    {34, 59_300},
    {35, 61_533},
    {36, 69_667},
    {37, 72_833},
    {38, 81_067},
    {39, 85_167}
  ]
  @duration 89_333

  @impl true
  def build(viewer) do
    rig = stand(@cameras_model)

    scene =
      new(id: 174, duration: @duration, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 1000, 0, 1500))
      |> end_transition(transition(@duration - 1000, 0x0, 0, 1000, 0, 1000))
      |> add_actor(rig, [visual_effect(@whole_scene)])

    scene =
      Enum.reduce(@cast, scene, &add_actor(&2, stand(&1), [visual_effect(@whole_scene)]))

    @doubles
    |> Enum.reduce(scene, fn {settler, soldier}, c ->
      settler = stand(settler)
      soldier = stand(soldier)

      c
      |> add_actor(settler, [visual_effect(@whole_scene)])
      |> actor_visibility(settler, @soldiers_from, true)
      |> add_actor(soldier, [visual_effect(@whole_scene)])
      |> actor_visibility(soldier, 0, true)
      |> actor_visibility(soldier, @soldiers_from, false)
    end)
    |> add_rig_shots(rig, @cameras)
    |> add_keyframes([
      visual_effect(@mute_game_audio, viewer.guid),
      visual_effect(@full_mix, viewer.guid)
    ])
  end

  @doc "The scene's length (ms)."
  def duration_ms, do: @duration

  defp stand(creature), do: actor(creature, 0x6, :math.pi(), @origin)
end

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

  Two things keep the actors in step. An actor's animation starts when its model is ready, and actors a tenth of a second
  apart show (a community tester saw Deadeye's hand in Sadie's belly: they walk arm in arm from 10.9 to 17.2 s, his hand
  16 cm from her spine all the way, 7 cm if they are 0.1 s apart).

    * The scene starts 3 s into the cinematic, behind the black of the opening fade, so that the models are loaded. The
      times above are the scene's own;
    * from the second take on, each take's own sequence (5646 to 5664, 7822 to 7831) starts at its cut on every actor,
      over the whole scene's. The last two takes' sequences (7841, 7842) have no VisualEffect: for them a second
      Deadeye and a second cameras' model, who have played the whole scene without a break, come in at the cut at
      81.067 s. Deadeye cries out over his wife there, and it has to fit the sound.

  Chosen here: those 3 s, and which cut the soldiers come in at, 17.2 s. Guessed: the fades at the start and the end.
  """
  use BezgelorWorld.Cinematic

  @origin {4353.266, -747.386, -5594.562}
  # The models load before the scene starts.
  @lead 3000

  @cameras_model 70_271
  @deadeye 70_280
  @cast Enum.to_list(70_272..70_277) ++ [71_761]
  # {the settler, the soldier who takes their place}
  @doubles [{70_278, 70_284}, {70_279, 70_283}]
  @soldiers_from @lead + 17_200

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
  # Of the sequences 5646 to 5664 and 7822 to 7831, one for each camera from the second on.
  @take_effects [11_097, 11_098, 15_318, 15_319, 15_320, 15_321, 15_322, 18_572, 18_190] ++
                  [18_573, 18_574, 18_575, 18_576, 18_577, 20_013, 20_014, 20_015, 20_016] ++
                  [19_480 | Enum.to_list(45_227..45_236)]
  # The first take without an effect of its own.
  @finale 81_067
  @duration @lead + 89_333

  @impl true
  def build(viewer) do
    rig = stand(@cameras_model)
    finale_rig = stand(@cameras_model)
    deadeye = stand(@deadeye)
    finale_deadeye = stand(@deadeye)
    {shots, finale_shots} = Enum.split_while(@cameras, fn {_camera, at} -> at < @finale end)

    scene =
      new(id: 174, duration: @duration, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 500, @lead - 500, 1500))
      |> end_transition(transition(@duration - 1000, 0x0, 0, 1000, 0, 1000))
      |> add_actor(rig, takes())
      |> add_actor(finale_rig, [whole_scene()])

    scene = Enum.reduce(@cast, scene, &add_actor(&2, stand(&1), takes()))

    @doubles
    |> Enum.reduce(scene, fn {settler, soldier}, c ->
      relay(c, {stand(settler), takes()}, {stand(soldier), takes()}, @soldiers_from)
    end)
    |> relay({deadeye, takes()}, {finale_deadeye, [whole_scene()]}, @lead + @finale)
    |> add_camera(camera(rig, shots, finale_rig, finale_shots))
    |> add_keyframes([
      visual_effect(@mute_game_audio, viewer.guid),
      visual_effect(@full_mix, viewer.guid, delay: @lead)
    ])
  end

  @doc "The scene's length (ms)."
  def duration_ms, do: @duration

  @doc "When the scene starts, behind the opening fade (ms)."
  def lead_ms, do: @lead

  defp whole_scene, do: visual_effect(@whole_scene, 0, delay: @lead)

  # The whole scene, and each take over it from its cut to the next.
  defp takes do
    cuts = for {_camera, at} <- @cameras, at > 0, do: at

    [
      whole_scene()
      | for {effect, from, to} <- Enum.zip([@take_effects, cuts, tl(cuts)]) do
          visual_effect(effect, 0, delay: @lead + from, duration: to - from)
        end
    ]
  end

  # `second` takes the place of `first` at `at`; both play from the start.
  defp relay(c, {first, first_plays}, {second, second_plays}, at) do
    c
    |> add_actor(first, first_plays)
    |> actor_visibility(first, at, true)
    |> add_actor(second, second_plays)
    |> actor_visibility(second, 0, true)
    |> actor_visibility(second, at, false)
  end

  defp camera(rig, [{first, 0} | shots], finale_rig, finale_shots) do
    cuts =
      for({id, at} <- shots, do: {rig, id, at}) ++
        for({id, at} <- finale_shots, do: {finale_rig, id, at})

    Enum.reduce(cuts, actor_camera(rig, first, 0, true, 0), fn {on, id, at}, camera ->
      camera |> camera_attach(on, @lead + at, id) |> camera_transition(@lead + at, 0, 0, 0, 0)
    end)
  end

  defp stand(creature), do: actor(creature, 0x6, :math.pi(), @origin)
end

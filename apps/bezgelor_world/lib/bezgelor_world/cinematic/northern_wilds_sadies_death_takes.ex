defmodule BezgelorWorld.Cinematic.NorthernWildsSadiesDeathTakes do
  @moduledoc "Test only: Sadie's death with every take's own sequence started at its cut, over the whole scene's."
  use BezgelorWorld.Cinematic

  @origin {4353.266, -747.386, -5594.562}
  # The models load before the scene starts.
  @lead 1500

  @cameras_model 70_271
  @cast Enum.to_list(70_272..70_277) ++ [70_280, 71_761]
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
  @duration @lead + 89_333

  @impl true
  def build(viewer) do
    rig = stand(@cameras_model)

    scene =
      new(id: 174, duration: @duration, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 500, 1000, 1500))
      |> end_transition(transition(@duration - 1000, 0x0, 0, 1000, 0, 1000))
      |> add_actor(rig, whole_scene())

    scene =
      Enum.reduce(@cast, scene, &add_actor(&2, stand(&1), whole_scene()))

    @doubles
    |> Enum.reduce(scene, fn {settler, soldier}, c ->
      settler = stand(settler)
      soldier = stand(soldier)

      c
      |> add_actor(settler, whole_scene())
      |> actor_visibility(settler, @soldiers_from, true)
      |> add_actor(soldier, whole_scene())
      |> actor_visibility(soldier, 0, true)
      |> actor_visibility(soldier, @soldiers_from, false)
    end)
    |> add_rig_shots(
      rig,
      for({camera, at} <- @cameras, do: {camera, if(at > 0, do: @lead + at, else: 0)})
    )
    |> add_keyframes([
      visual_effect(@mute_game_audio, viewer.guid),
      visual_effect(@full_mix, viewer.guid, delay: @lead)
    ])
  end

  @doc "The scene's length (ms)."
  def duration_ms, do: @duration

  @doc "When the scene starts, behind the opening fade (ms)."
  def lead_ms, do: @lead

  # {effect, from, to} of the sequences 5646 to 5664 and 7822 to 7831; the last two takes have no effect.
  @take_effects [11_097, 11_098, 15_318, 15_319, 15_320, 15_321, 15_322, 18_572, 18_190] ++
                  [18_573, 18_574, 18_575, 18_576, 18_577, 20_013, 20_014, 20_015, 20_016] ++
                  [19_480 | Enum.to_list(45_227..45_236)]

  defp whole_scene do
    starts = for {_, at} <- @cameras, at > 0, do: at

    takes =
      for {effect, from, to} <- Enum.zip([@take_effects, starts, tl(starts)]),
          do: visual_effect(effect, 0, delay: @lead + from, duration: to - from)

    [visual_effect(@whole_scene, 0, delay: @lead) | takes]
  end

  defp stand(creature), do: actor(creature, 0x6, :math.pi(), @origin)
end

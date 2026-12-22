defmodule BezgelorWorld.Cinematic.ServerTrailer.Brawl do
  @moduledoc """
  The last part of the server trailer (`BezgelorWorld.Cinematic.ServerTrailer`): four duels, one fighter of each playable race, the
  Exiles on the left and the Dominion on the right. It ends on all eight at once, the picture the edit slows to a standstill.

  The fighters are the client's own champions (the tributes of the Levian Bay adventure, two of the Northern Wilds adventure), and
  their moves are the caster effects of the spells of their class: a VisualEffect that plays the body's sequence, one or more for
  the weapon's trail or muzzle flash, and the sound.

  Chosen here: who fights whom, the places, the rhythm (in a duel the two strike by turns, so neither one's flinch cuts off the
  other's blow) and the cameras. They stand on the terrain around the viewer, or at the viewer's height where the server has no
  terrain height or it is a floor's thickness off (a bridge, a building).
  """
  use BezgelorWorld.Cinematic

  alias BezgelorCore.Telegraph
  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic.ServerTrailer

  @duration 20_000
  @finale 13_000

  @combat_stance 1961
  @flinch 1484
  @flinch_after 400
  @beat 900

  # A floor this much above or below the terrain is something else than the terrain.
  @same_ground 4.0

  # Each move is what the client shows on the caster: `{VisualEffect, how long}`, 0 for one that ends by itself.
  @moves %{
    # Warrior: Relentless Strikes, Rampage, Whirlwind
    strike_1: [{13_325, 0}, {13_365, 0}, {26_913, 0}],
    strike_2: [{6363, 0}, {13_366, 0}, {26_913, 0}],
    strike_3: [{6364, 0}, {13_367, 0}, {26_913, 0}],
    rampage_1: [{38_897, 0}, {39_175, 0}, {30_839, 0}],
    rampage_2: [{38_898, 0}, {39_176, 0}, {30_839, 0}],
    # Stalker: Shred, Impale, Shredding Strike
    shred: [{10_822, 0}, {10_950, 0}, {12_082, 0}],
    impale: [{11_285, 0}, {11_498, 0}, {14_876, 0}],
    shredding: [{11_288, 0}, {11_509, 0}, {11_510, 0}, {11_511, 0}, {11_512, 0}, {12_082, 0}],
    # Spellslinger: Pistol Shot, left and right, and Quick Draw
    shot_left: [{1613, 0}, {7141, 0}, {3779, 0}],
    shot_right: [{2028, 0}, {7142, 0}, {3779, 0}],
    quick_draw: [{11_153, 0}, {13_592, 0}, {3779, 0}],
    # Engineer: Electrocute, Pulse Blast
    electrocute: [{19_207, 800}, {22_245, 800}, {25_322, 800}],
    pulse_blast: [{19_117, 0}, {25_400, 0}],
    # Medic: Discharge, Gamma Rays
    discharge: [
      {20_583, 800},
      {20_584, 800},
      {20_585, 800},
      {20_586, 800},
      {20_587, 800},
      {23_681, 800}
    ],
    gamma_rays: [{19_248, 500}, {31_190, 0}],
    # Esper: Mind Burst, Telekinetic Strike
    mind_burst: [{5686, 0}, {5851, 0}, {5852, 0}, {5961, 0}],
    telekinetic: [{5562, 500}, {5924, 500}, {35_142, 0}]
  }

  # `{Creature2, {metres to the right, metres to the back}, moves}`: the Exile, then the Dominion fighter.
  @duels [
    # Hevruk, Granok Warrior, and Durazen, Draken Warrior
    {{67_592, {-1.4, 0.0}, [:strike_1, :strike_2, :strike_3, :rampage_1]},
     {67_589, {1.4, 0.0}, [:rampage_1, :rampage_2, :strike_3]}},
    # Virna Cutter, Human Spellslinger, and Lectro, Mechari Engineer
    {{67_590, {-5.5, 6.0}, [:shot_left, :shot_right, :quick_draw]},
     {25_707, {5.0, 7.0}, [:electrocute, :pulse_blast]}},
    # Jeck Darkthistle, Aurin Stalker, and "Psycho" Tziti, Chua Medic
    {{67_593, {-7.5, 1.0}, [:shred, :impale, :shredding]},
     {67_582, {-5.0, 0.0}, [:discharge, :gamma_rays]}},
    # Kovrin Ulovic, Mordesh Medic, and Empirius, Cassian Esper
    {{67_586, {4.8, 1.0}, [:gamma_rays, :discharge]},
     {25_706, {9.0, 0.0}, [:mind_burst, :telekinetic]}}
  ]

  # `{when, the camera's place, what it looks at}`, both `{right, back, up}`.
  @shots [
    {0, {0.0, -11.0, 2.6}, {0.0, 3.0, 1.2}},
    {2500, {-0.6, -4.2, 1.1}, {0.1, 0.0, 1.4}},
    {5000, {-8.0, 3.2, 2.2}, {2.5, 6.6, 1.2}},
    {7500, {-6.8, -3.8, 0.9}, {-6.2, 0.5, 1.1}},
    {10_000, {6.2, -5.2, 1.3}, {7.0, 0.5, 1.3}},
    {@finale, {0.0, -9.0, 1.5}, {0.0, 3.0, 1.5}}
  ]

  @impl true
  def build(viewer) do
    scene = ServerTrailer.framed(@duration, 300)
    scene = Enum.reduce(@duels, scene, &duel(&2, viewer, &1))
    Enum.reduce(@shots, scene, &add_camera(&2, shot(viewer, &1)))
  end

  @doc "The fighters, `{Creature2, {metres to the right, metres to the back}}`, the Exile before the Dominion one of each duel."
  def fighters, do: Enum.flat_map(@duels, fn {{a, at, _}, {b, bt, _}} -> [{a, at}, {b, bt}] end)

  defp duel(
         scene,
         viewer,
         {{exile, exile_at, exile_moves}, {dominion, dominion_at, dominion_moves}}
       ) do
    left = ground(viewer, exile_at)
    right = ground(viewer, dominion_at)

    scene
    |> add_fighter(exile, left, right, fight(exile_moves, 0, @beat))
    |> add_fighter(dominion, right, left, fight(dominion_moves, @beat, 0))
  end

  defp add_fighter(scene, creature, at, opponent, effects) do
    stance = visual_effect(@combat_stance, 0, duration: @duration)

    add_actor(scene, actor(creature, 0x6, Telegraph.angle_to(at, opponent), at), [
      stance | effects
    ])
  end

  # A fighter's blows from `first` on, and its flinches at the opponent's, from `opponent_first` on.
  defp fight(moves, first, opponent_first) do
    blows =
      for {at, move} <- Enum.zip(beats(first), Stream.cycle(moves)),
          {effect, held} <- @moves[move],
          do: visual_effect(effect, 0, delay: at, duration: held)

    blows ++
      for(at <- beats(opponent_first), do: visual_effect(@flinch, 0, delay: at + @flinch_after))
  end

  # The last blow still ends before the scene does.
  defp beats(first),
    do: Enum.take_while(Stream.iterate(first, &(&1 + 2 * @beat)), &(&1 < @duration - @beat))

  defp shot(viewer, {delay, {right, back, up}, {to_right, to_back, to_up}}) do
    [
      %World.ServerCinematicCameraPosVel{
        delay: delay,
        position: above(viewer, {right, back}, up)
      },
      %World.ServerCinematicCameraPosVel{
        delay: delay,
        position: above(viewer, {to_right, to_back}, to_up),
        target: true
      }
    ]
    |> camera_transition(delay, 0, 0, 0, 0)
  end

  defp above(viewer, place, up) do
    {x, y, z} = ground(viewer, place)
    {x, y + up, z}
  end

  # The scene looks along -Z, a unit's forward at yaw 0: right is +X, back is -Z.
  defp ground(%{position: {x, y, z}} = viewer, {right, back}) do
    {x, z} = {x + right, z - back}

    case viewer[:world_id] && BezgelorData.Terrain.height_at(viewer.world_id, x, z) do
      height when is_number(height) and abs(height - y) <= @same_ground -> {x, height, z}
      _ -> {x, y, z}
    end
  end
end

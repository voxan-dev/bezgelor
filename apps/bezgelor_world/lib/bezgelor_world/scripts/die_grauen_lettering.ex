defmodule BezgelorWorld.Scripts.DieGrauenLettering do
  @moduledoc """
  Every playable race and sex writes "DIE GRAUEN" with themselves on the Eldan plateau of Western Grimvault (world 1061).

  `/c script signal grauen` lines them up in front of the camera, one for each dot of the letters, and plays
  `BezgelorWorld.Cinematic.DieGrauenLettering` to everyone in the zone: they salute one file after the other, run to
  their places rank by rank, turn to the camera and kneel letter by letter, and the colour goes out of the picture. They
  stay kneeling there. `grauen` again starts over, `grauen_off` takes them away.

  They are creatures of the zone, not actors of the cinematic: an actor can only move along a Spline2 row of the client,
  and the client has none here.

  All of this is designed; nothing like it was on retail. A letter is seven rows, `#` a figure. The words need as many
  figures as the line-up has places (`@files` x `@ranks`).
  """
  use BezgelorWorld.Script, map: 1061

  alias BezgelorWorld.Cinematic.DieGrauenLettering

  # The middle of the words. The floor is flat and bare from z -4254 to -4279 (x 107 to 190), and again behind the
  # floor strip from -4243 to -4213, where they line up (the client's terrain and the collision of its props).
  @center {144.0, -890.25, -4266.25}

  # The strip of Eldan circuitry between the two: its edges, seen as `front` (`place/2`), and its height.
  @strip {-22.7, -21.9, -13.4, -12.6}
  @strip_height 0.6

  @d ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."]
  @i ["###", ".#.", ".#.", ".#.", ".#.", ".#.", "###"]
  @e ["#####", "#....", "#....", "####.", "#....", "#....", "#####"]
  @g [".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".###."]
  @r ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"]
  @a [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"]
  @u ["#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."]
  @n ["#...#", "#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#"]
  @lines [[@d, @i, @e], [@g, @r, @a, @u, @e, @n]]

  @dot 1.5
  @rows 7
  # Empty rows between the two lines.
  @between 2

  # The line-up, behind the words.
  @files 15
  @file_gap 2.0
  @ranks 10
  @rank_gap 1.45
  @line_up 24.75

  # Each race and sex a player can have, townspeople whose clothes the client picks (Creature2): the front rank from the
  # left. Chua have one sex.
  @figures [
    # Exile human, Granok, Aurin and Mordesh, men and women
    47_757,
    47_758,
    47_759,
    47_762,
    47_763,
    47_764,
    47_765,
    47_766,
    # Cassian, Draken and Mechari, men and women, and Chua
    40_564,
    40_562,
    40_568,
    40_571,
    40_565,
    40_567,
    40_575
  ]
  @neutral 219

  # A rank starts this many figures further along than the one before it, so that the races mix in the letters.
  @rank_shift 4

  # The Jacked Jabbits that live here are out of the players' sight while the film runs.
  @wildlife {:creature_id, 46_459}

  # The speed of all these models' own run (Default_Run), so the feet do not slide.
  @run 8.0
  @salute 30
  # StandState 7 with Emote 20 (Default_Emote_Kneel_Loop): down on one knee until told otherwise.
  @kneeling 7
  @kneel 20

  # From the signal until the cinematic starts: the client loads the figures.
  @load_ms 4_000
  # From here on in the cinematic's time.
  @salute_at 700
  @salute_file_ms 520
  @go_at 9_000
  @rank_ms 450
  @turn_ms 300
  @kneel_at 24_000
  @kneel_letter_ms 280

  @doc "The middle of the words."
  def center, do: @center

  @doc "The distance between two dots of a letter (m)."
  def dot, do: @dot

  @doc """
  Every figure: `%{creature:, file:, from:, path:, to:, go_at:, turn_at:, kneel_at:}`, its place in the line-up, the way to its
  place in the words, and when it leaves, turns to the camera and kneels (ms into the cinematic).
  """
  def figures do
    dots()
    |> Enum.chunk_every(@files)
    |> Enum.with_index()
    |> Enum.flat_map(fn {dots, rank} ->
      # Rank by rank from the front, the rows of the words farthest to the front first; in a rank from the left, so that
      # no two run through each other.
      dots
      |> Enum.sort_by(& &1.right)
      |> Enum.with_index(&figure(&1, &2, rank))
    end)
  end

  defp figure(dot, file, rank) do
    from = {(file - (@files - 1) / 2) * @file_gap, -(@line_up + rank * @rank_gap)}
    path = path(from, {dot.right, dot.front})
    go_at = @go_at + rank * @rank_ms

    %{
      creature: Enum.at(@figures, rem(file + rank * @rank_shift, length(@figures))),
      file: file,
      from: place(from, 0.0),
      path: path,
      to: List.last(path),
      go_at: go_at,
      turn_at: go_at + run_ms([place(from, 0.0) | path]),
      kneel_at: @kneel_at + dot.letter * @kneel_letter_ms
    }
  end

  @impl true
  def on_signal("grauen", _data, _ctx) do
    clear() ++
      [{:hide_from, :players, @wildlife}] ++
      Enum.flat_map(Enum.with_index(figures()), fn {figure, i} ->
        [
          {:spawn, figure.creature, figure.from,
           tag: {:figure, i}, yaw: 0.0, faction: @neutral, keep_height: true},
          {:set_flags, who(i), %{invulnerable: true, passive: true, stationary: true}},
          {:timer, {:salute, i}, @load_ms + @salute_at + figure.file * @salute_file_ms},
          {:timer, {:go, i}, @load_ms + figure.go_at, figure.path},
          {:timer, {:turn, i}, @load_ms + figure.turn_at, figure.to},
          {:timer, {:kneel, i}, @load_ms + figure.kneel_at}
        ]
      end) ++
      [
        {:timer, :cinematic, @load_ms},
        {:timer, :wildlife, @load_ms + DieGrauenLettering.duration_ms()}
      ]
  end

  def on_signal("grauen_off", _data, _ctx), do: clear()
  def on_signal(_name, _data, _ctx), do: :ok

  @impl true
  def on_timer(:cinematic, _data, _ctx), do: [{:cinematic, :players, DieGrauenLettering}]
  def on_timer(:wildlife, _data, _ctx), do: [{:show_to, :players, @wildlife}]
  def on_timer({:salute, i}, _data, _ctx), do: [{:emote, who(i), @salute, :silent}]
  def on_timer({:go, i}, path, _ctx), do: [{:move_path, who(i), path, @run}]

  def on_timer({:turn, i}, {x, y, z}, _ctx), do: [{:face, who(i), {x, y, z - 10}, @turn_ms}]

  def on_timer({:kneel, i}, _data, _ctx),
    do: [{:stand_state, who(i), @kneeling, @kneel, :held}]

  defp clear do
    [{:cancel_timers}, {:show_to, :players, @wildlife}] ++
      for i <- 0..(@files * @ranks - 1), do: {:despawn, who(i)}
  end

  defp who(i), do: {:spawned, {:figure, i}}

  # Every dot, the row farthest to the front first: `%{right:, front:, letter:}` from the middle of the words. The letters
  # count on through both lines.
  defp dots do
    height = length(@lines) * @rows + (length(@lines) - 1) * @between

    {dots, _letters} =
      Enum.flat_map_reduce(Enum.with_index(@lines), 0, fn {line, l}, first ->
        width = Enum.sum(for letter <- line, do: columns(letter) + 1) - 1

        {dots, _column} =
          line
          |> Enum.with_index(first)
          |> Enum.flat_map_reduce(0, fn {letter, n}, column ->
            dots =
              for {row, r} <- Enum.with_index(letter),
                  {"#", c} <- Enum.with_index(String.graphemes(row)) do
                %{
                  right: (column + c - (width - 1) / 2) * @dot,
                  front: (l * (@rows + @between) + r - (height - 1) / 2) * @dot,
                  letter: n
                }
              end

            # One empty column between two letters.
            {dots, column + columns(letter) + 1}
          end)

        {dots, first + length(line)}
      end)

    Enum.sort_by(dots, &{-&1.front, &1.right})
  end

  defp columns([row | _]), do: String.length(row)

  # Straight there, up onto the strip and down again on the way.
  defp path({right1, front1}, {right2, front2} = to) do
    {up1, up2, down1, down2} = @strip

    over =
      for {front, height} <- [
            {up1, 0.0},
            {up2, @strip_height},
            {down1, @strip_height},
            {down2, 0.0}
          ] do
        right = right1 + (right2 - right1) * (front - front1) / (front2 - front1)
        place({right, front}, height)
      end

    over ++ [place(to, 0.0)]
  end

  # The camera looks along +Z: right is -X, the front is -Z.
  defp place({right, front}, height) do
    {x, y, z} = @center
    {x - right, y + height, z - front}
  end

  defp run_ms(path) do
    metres =
      path
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [{x1, y1, z1}, {x2, y2, z2}] ->
        :math.sqrt((x2 - x1) ** 2 + (y2 - y1) ** 2 + (z2 - z1) ** 2)
      end)
      |> Enum.sum()

    ceil(metres / @run * 1000)
  end
end

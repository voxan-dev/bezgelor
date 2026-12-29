defmodule BezgelorWorld.Scripts.DieGrauenLettering do
  @moduledoc """
  Every playable race and sex writes "DIE GRAUEN" with themselves on the Eldan plateau of Western Grimvault (world 1061).

  `/c script signal grauen` lines them up in front of the camera, one for each dot of the letters, and plays
  `BezgelorWorld.Cinematic.DieGrauenLettering` to everyone in the zone: they salute one file after the other, run to
  their places rank by rank, turn to the camera and kneel letter by letter, and the colour goes out of the picture. They
  stay kneeling there. `grauen` again starts over, `grauen_off` takes them away.

  They are creatures of the zone, not actors of the cinematic: an actor can only move along a Spline2 row of the client,
  and the client has none here.

  The same show runs with bosses looking on: before Avatus (`BezgelorWorld.Scripts.DieGrauenAvatus`) and on the ice
  (`BezgelorWorld.Scripts.DieGrauenIce`) in the Datascape, and on the platforms of Experiment X-89 in the Genetic Archives
  (`BezgelorWorld.Scripts.DieGrauenX89`). What differs between them is a stage (`t:stage/0`), and this module does the rest.

  All of this is designed; nothing like it was on retail. A letter is seven rows, `#` a figure. The words need as many
  figures as the line-up has places (`@files` x `@ranks`).
  """
  use BezgelorWorld.Script, map: 1061

  alias BezgelorWorld.Cinematic.DieGrauenLettering

  @typedoc """
  Where the words are written and when:

    * `center` - their middle, on the floor
    * `dot`, `row` - the distance between two columns and between two rows of a letter (m)
    * `line_up` - how far behind the middle the front rank stands (m)
    * `ledges` - `[{front, height}]`: points on the way there, in front of the middle (m), at which the floor is `height`
      higher than at the middle
    * `wildlife` - who is out of the players' sight while the film runs
    * `lamps` - `[{creature, scale, height}]`: what lights up with a figure as it kneels, on its place, `height` over the
      floor (m)
    * `onlookers` - `[%{creature:, at: {right, front}, height:, scale:}]`: who looks on, from the middle of the words (m)
    * `calls`, `call_ms` - when the onlookers call out (ms into the film), and how long the shout of their model is
    * `film` - the cinematic
    * `salute_at`, `go_at`, `kneel_at` - when the first of them salutes, runs and kneels (ms into the film)
  """
  @type stage :: map()

  # The floor is flat and bare from z -4254 to -4279 (x 107 to 190), and again behind the floor strip from -4243 to
  # -4213, where they line up (the client's terrain and the collision of its props). The strip of Eldan circuitry between
  # the two is 0.6 m high. The Jacked Jabbits (46459) live here.
  @stage %{
    center: {144.0, -890.25, -4266.25},
    dot: 1.5,
    row: 1.5,
    line_up: 24.75,
    ledges: [{-22.7, 0.0}, {-21.9, 0.6}, {-13.4, 0.6}, {-12.6, 0.0}],
    wildlife: {:creature_id, 46_459},
    lamps: [],
    onlookers: [],
    calls: [],
    call_ms: 0,
    film: DieGrauenLettering,
    salute_at: 700,
    go_at: 9_000,
    kneel_at: 24_000
  }

  @d ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."]
  @i ["###", ".#.", ".#.", ".#.", ".#.", ".#.", "###"]
  @e ["#####", "#....", "#....", "####.", "#....", "#....", "#####"]
  @g [".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".###."]
  @r ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"]
  @a [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"]
  @u ["#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."]
  @n ["#...#", "#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#"]
  @lines [[@d, @i, @e], [@g, @r, @a, @u, @e, @n]]

  @rows 7
  # Empty rows between the two lines.
  @between 2

  # The line-up, behind the words.
  @files 15
  @file_gap 2.0
  @ranks 10
  @rank_gap 1.45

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

  # StandState 7 with Emote 67 (Default_Cast_Action_Shout), and back to the model's own stance.
  @calling 7
  @call 67
  @standing 0

  # A signal is for the stage the GM who gives it is at.
  @earshot 250.0

  # The speed of all these models' own run (Default_Run), so the feet do not slide.
  @run 8.0
  @salute 30
  # StandState 7 with Emote 20 (Default_Emote_Kneel_Loop): down on one knee until told otherwise.
  @kneeling 7
  @kneel 20

  # From the signal until the cinematic starts: the client loads the figures.
  @load_ms 4_000
  @salute_file_ms 520
  @rank_ms 450
  @turn_ms 300
  @kneel_letter_ms 280

  @doc "The stage in Western Grimvault."
  @spec stage() :: stage()
  def stage, do: @stage

  @doc """
  Every figure: `%{creature:, file:, from:, path:, to:, go_at:, turn_at:, kneel_at:}`, its place in the line-up, the way to its
  place in the words, and when it leaves, turns to the camera and kneels (ms into the cinematic).
  """
  @spec figures(stage()) :: [map()]
  def figures(stage) do
    dots(stage)
    |> Enum.chunk_every(@files)
    |> Enum.with_index()
    |> Enum.flat_map(fn {dots, rank} ->
      # Rank by rank from the front, the rows of the words farthest to the front first; in a rank from the left, so that
      # no two run through each other.
      dots
      |> Enum.sort_by(& &1.right)
      |> Enum.with_index(&figure(stage, &1, &2, rank))
    end)
  end

  defp figure(stage, dot, file, rank) do
    from = {(file - (@files - 1) / 2) * @file_gap, -(stage.line_up + rank * @rank_gap)}
    path = path(stage, from, {dot.right, dot.front})
    go_at = stage.go_at + rank * @rank_ms

    %{
      creature: Enum.at(@figures, rem(file + rank * @rank_shift, length(@figures))),
      file: file,
      from: place(stage, from, 0.0),
      path: path,
      to: List.last(path),
      go_at: go_at,
      turn_at: go_at + run_ms([place(stage, from, 0.0) | path]),
      kneel_at: stage.kneel_at + dot.letter * @kneel_letter_ms
    }
  end

  @doc "The show from the start: who is still there from the last one goes, all line up, and the film starts."
  @spec start(stage()) :: [tuple()]
  def start(stage) do
    clear(stage) ++
      [{:hide_from, :players, stage.wildlife}] ++
      Enum.flat_map(Enum.with_index(figures(stage)), fn {figure, i} ->
        [
          {:spawn, figure.creature, figure.from,
           tag: {:figure, i}, yaw: 0.0, faction: @neutral, keep_height: true, scenery: true},
          {:set_flags, who(i), %{invulnerable: true, passive: true, stationary: true}},
          {:timer, {:salute, i}, @load_ms + stage.salute_at + figure.file * @salute_file_ms},
          {:timer, {:go, i}, @load_ms + figure.go_at, figure.path},
          {:timer, {:turn, i}, @load_ms + figure.turn_at, figure.to},
          {:timer, {:kneel, i}, @load_ms + figure.kneel_at, {figure.to, stage.lamps}}
        ]
      end) ++
      Enum.flat_map(Enum.with_index(stage.onlookers), fn {onlooker, n} ->
        [
          {:spawn, onlooker.creature, place(stage, onlooker.at, onlooker.height),
           tag: {:onlooker, n},
           yaw: 0.0,
           faction: @neutral,
           scale: onlooker.scale,
           keep_height: true,
           scenery: true},
          {:set_flags, onlooker(n), %{invulnerable: true, passive: true, stationary: true}}
        ]
      end) ++
      for at <- stage.calls,
          {_, n} <- Enum.with_index(stage.onlookers),
          timer <- [
            {:timer, {:call, n, at}, @load_ms + at},
            {:timer, {:quiet, n, at}, @load_ms + at + stage.call_ms}
          ] do
        timer
      end ++
      [
        {:timer, :cinematic, @load_ms, stage.film},
        {:timer, :wildlife, @load_ms + stage.film.duration_ms(), stage.wildlife}
      ]
  end

  @doc "All of them away, and the wildlife back in sight."
  @spec clear(stage()) :: [tuple()]
  def clear(stage) do
    figures =
      for i <- 0..(@files * @ranks - 1),
          who <- [who(i) | for(n <- lamp_numbers(stage), do: lamp(i, n))],
          do: {:despawn, who}

    onlookers = for {_, n} <- Enum.with_index(stage.onlookers), do: {:despawn, onlooker(n)}
    [{:cancel_timers}, {:show_to, :players, stage.wildlife}] ++ figures ++ onlookers
  end

  @doc "Whether the GM who gives the signal is at this stage: the Datascape has two."
  @spec here?(map(), stage()) :: boolean()
  def here?(%{position: {x, _, z}}, %{center: {cx, _, cz}}),
    do: :math.sqrt((x - cx) ** 2 + (z - cz) ** 2) < @earshot

  def here?(_data, _stage), do: false

  @doc "From `start/1` until the film starts (ms)."
  def load_ms, do: @load_ms

  @impl true
  def on_signal("grauen", _data, _ctx), do: start(@stage)
  def on_signal("grauen_off", _data, _ctx), do: clear(@stage)
  def on_signal(_name, _data, _ctx), do: :ok

  @impl true
  def on_timer(:cinematic, film, _ctx), do: [{:cinematic, :players, film}]
  def on_timer(:wildlife, who, _ctx), do: [{:show_to, :players, who}]
  def on_timer({:call, n, _}, _data, _ctx), do: [{:stand_state, onlooker(n), @calling, @call}]
  def on_timer({:quiet, n, _}, _data, _ctx), do: [{:stand_state, onlooker(n), @standing}]
  def on_timer({:salute, i}, _data, _ctx), do: [{:emote, who(i), @salute, :silent}]
  def on_timer({:go, i}, path, _ctx), do: [{:move_path, who(i), path, @run}]

  def on_timer({:turn, i}, {x, y, z}, _ctx), do: [{:face, who(i), {x, y, z - 10}, @turn_ms}]

  def on_timer({:kneel, i}, {{x, y, z}, lamps}, _ctx) do
    [
      {:stand_state, who(i), @kneeling, @kneel, :held}
      | Enum.flat_map(Enum.with_index(lamps), fn {{creature, scale, height}, n} ->
          [
            {:spawn, creature, {x, y + height, z},
             tag: {:lamp, i, n},
             yaw: 0.0,
             faction: @neutral,
             scale: scale,
             keep_height: true,
             scenery: true},
            {:set_flags, lamp(i, n), %{invulnerable: true, passive: true, stationary: true}}
          ]
        end)
    ]
  end

  defp who(i), do: {:spawned, {:figure, i}}
  defp onlooker(n), do: {:spawned, {:onlooker, n}}
  defp lamp(i, n), do: {:spawned, {:lamp, i, n}}
  defp lamp_numbers(%{lamps: lamps}), do: Enum.to_list(0..(length(lamps) - 1)//1)

  # Every dot, the row farthest to the front first: `%{right:, front:, letter:}` from the middle of the words. The letters
  # count on through both lines.
  defp dots(stage) do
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
                  right: (column + c - (width - 1) / 2) * stage.dot,
                  front: (l * (@rows + @between) + r - (height - 1) / 2) * stage.row,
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

  # Straight there, over the ledges on the way.
  defp path(stage, {right1, front1}, {right2, front2} = to) do
    over =
      for {front, height} <- stage.ledges do
        right = right1 + (right2 - right1) * (front - front1) / (front2 - front1)
        place(stage, {right, front}, height)
      end

    over ++ [place(stage, to, 0.0)]
  end

  # The camera looks along +Z: right is -X, the front is -Z.
  defp place(stage, {right, front}, height) do
    {x, y, z} = stage.center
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

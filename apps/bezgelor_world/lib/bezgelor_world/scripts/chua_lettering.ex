defmodule BezgelorWorld.Scripts.ChuaLettering do
  @moduledoc """
  Chuas write "DRED" with themselves on the flat ground of the client's test island (world 1346).

  `/c script signal dred` lines them up, one for each dot of the letters, and plays
  `BezgelorWorld.Cinematic.ChuaLettering` to everyone in the zone: they salute, walk to their places letter by letter,
  turn to the camera and lie down. They stay lying there. `dred` again starts over, `dred_off` takes them away.

  The Chuas are creatures of the zone, not actors of the cinematic: an actor can only move along a Spline2 row of the
  client, and the client has none here.

  All of this is designed; nothing like it was on retail. The word is `@letters`: a letter is seven rows of five, `#` a
  Chua. Every letter needs the same number of Chuas as its block in the line-up has places (`@files` x `@ranks`).
  """
  use BezgelorWorld.Script, map: 1346

  alias BezgelorWorld.Cinematic.ChuaLettering

  # The middle of the word. The ground is flat for more than 60 m around it, with no props.
  @center {-3629.148, -911.0, -6216.758}

  @d ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."]
  @r ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"]
  @e ["#####", "#....", "#....", "####.", "#....", "#....", "#####"]
  @letters [@d, @r, @e, @d]

  # A Chua curled up asleep is about 1.1 m by 1.2 m (the box of the sequence Default_Sleep in Chua_M.m3).
  @dot 1.3
  @columns 5
  @rows 7

  # The line-up: a block of 6 files and 3 ranks behind each letter.
  @files 6
  @ranks 3
  @rank_gap 1.6
  @line_up 8.0

  # Neutral Chuas in different clothes (Creature2).
  @chuas [23_900, 24_324, 27_946, 23_903, 24_313]
  @neutral 219

  # The speed of the model's own walk (Default_Walk), so the feet do not slide.
  @walk 3.0
  @salute 30
  # StandState 2 with Emote 32 (/sleep): the model lies down (Default_StandtoSleep, 5.6 s) and stays (Default_Sleep).
  @lying 2
  @sleep 32

  # From the signal until the cinematic starts: the client loads the Chuas.
  @load_ms 3_000
  # From here on in the cinematic's time.
  @salute_at 2_500
  @go_at 5_000
  @letter_ms 1_200
  @rank_ms 300
  @turn_ms 300

  @doc "The middle of the word."
  def center, do: @center

  @doc """
  Every Chua: `%{creature:, from:, to:, go_at:, lie_at:}`, its place in the line-up and in the word, and when it leaves the
  one and lies down in the other (ms into the cinematic).
  """
  def chuas do
    for {letter, l} <- Enum.with_index(@letters), {{from, rank}, to} <- block(letter, l) do
      go_at = @go_at + l * @letter_ms + rank * @rank_ms
      %{from: from, to: to, go_at: go_at, turn_at: go_at + walk_ms(from, to)}
    end
    |> Enum.with_index(fn chua, i ->
      Map.merge(chua, %{
        creature: Enum.at(@chuas, rem(i, length(@chuas))),
        lie_at: chua.turn_at + @turn_ms
      })
    end)
  end

  @impl true
  def on_signal("dred", _data, _ctx) do
    chuas = Enum.with_index(chuas())

    clear() ++
      Enum.flat_map(chuas, fn {chua, i} ->
        [
          {:spawn, chua.creature, chua.from,
           tag: {:chua, i}, yaw: :math.pi(), faction: @neutral, keep_height: true},
          {:set_flags, {:spawned, {:chua, i}},
           %{invulnerable: true, passive: true, stationary: true}},
          {:timer, {:go, i}, @load_ms + chua.go_at, chua.to},
          {:timer, {:turn, i}, @load_ms + chua.turn_at, chua.to},
          {:timer, {:lie, i}, @load_ms + chua.lie_at}
        ]
      end) ++
      [{:timer, :cinematic, @load_ms}, {:timer, :salute, @load_ms + @salute_at}]
  end

  def on_signal("dred_off", _data, _ctx), do: clear()
  def on_signal(_name, _data, _ctx), do: :ok

  @impl true
  def on_timer(:cinematic, _data, _ctx), do: [{:cinematic, :players, ChuaLettering}]

  def on_timer(:salute, _data, _ctx),
    do: for(i <- everyone(), do: {:emote, {:spawned, {:chua, i}}, @salute, :silent})

  def on_timer({:go, i}, to, _ctx), do: [{:move_to, {:spawned, {:chua, i}}, to, @walk}]

  def on_timer({:turn, i}, {x, y, z}, _ctx),
    do: [{:face, {:spawned, {:chua, i}}, {x, y, z + 10}, @turn_ms}]

  def on_timer({:lie, i}, _data, _ctx),
    do: [{:stand_state, {:spawned, {:chua, i}}, @lying, @sleep, :held}]

  defp clear,
    do: [{:cancel_timers} | for(i <- everyone(), do: {:despawn, {:spawned, {:chua, i}}})]

  defp everyone, do: 0..(length(chuas()) - 1)

  # `[{{place in the line-up, rank}, place in the word}]` of letter number `l`. The files of the block, from the left,
  # take the dots from the left, and of a file the front rank the dot farthest to the front: no two walk through each other
  # for long.
  defp block(letter, l) do
    dots =
      for {row, r} <- Enum.with_index(letter),
          {"#", c} <- Enum.with_index(String.graphemes(row)),
          do: {c, r}

    places =
      for file <- 0..(@files - 1), rank <- 0..(@ranks - 1) do
        across = letter_middle(l) + (file - (@files - 1) / 2) * @dot
        {place(across, -(@line_up + rank * @rank_gap)), rank}
      end

    targets =
      dots
      |> Enum.sort()
      |> Enum.chunk_every(@ranks)
      |> Enum.flat_map(fn file -> Enum.sort_by(file, fn {_c, r} -> -r end) end)
      |> Enum.map(fn {c, r} ->
        place(letter_middle(l) + (c - (@columns - 1) / 2) * @dot, (r - (@rows - 1) / 2) * @dot)
      end)

    Enum.zip(places, targets)
  end

  # One empty column between two letters.
  defp letter_middle(l), do: (l - (length(@letters) - 1) / 2) * (@columns + 1) * @dot

  # The camera looks along -Z: right is +X, the front is +Z.
  defp place(right, front) do
    {x, y, z} = @center
    {x + right, y, z + front}
  end

  defp walk_ms({x1, _, z1}, {x2, _, z2}),
    do: ceil(:math.sqrt((x2 - x1) ** 2 + (z2 - z1) ** 2) / @walk * 1000)
end

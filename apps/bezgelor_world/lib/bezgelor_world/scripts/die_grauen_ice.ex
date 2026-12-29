defmodule BezgelorWorld.Scripts.DieGrauenIce do
  @moduledoc """
  "DIE GRAUEN" (`BezgelorWorld.Scripts.DieGrauenLettering`) on the ice of the Glacial Fortress in the Datascape (world 1333),
  with two Frost-Boulder Avalanches looking on.

  `/c script signal grauen` on the ice starts it over, `grauen_off` ends it. Avatus' room in the same world has a show of its
  own (`BezgelorWorld.Scripts.DieGrauenAvatus`): the one the GM is at runs.

  The onlookers are the unused "icy guardian flavor" (Creature2 62289: the minibosses' look, with no fight), made friendly
  and as large as they are. The minibosses (31677, 56200) are not changed.

  All of this is designed; nothing like it was on retail.
  """
  use BezgelorWorld.Script, map: 1333

  alias BezgelorWorld.Cinematic.DieGrauenIce, as: Film
  alias BezgelorWorld.Scripts.DieGrauenLettering

  # The Creature2 is 0.6 of the model, the minibosses 1.6 and 1.5.
  @scale 2.7

  @stage %{
    # The frozen lake, flat to 0.1 m under the words and the line-up (the client's terrain and the collision of its props).
    center: {3568.0, -746.75, -3361.0},
    dot: 1.5,
    row: 1.7,
    line_up: 8.0,
    ledges: [],
    wildlife: {:creature_id, 31_677},
    lamps: [{49_497, 0.5, 0.0}, {28_935, 0.17, 0.15}],
    # On the shore, which rises to the left.
    onlookers: [
      %{creature: 62_289, at: {-13.0, -31.0}, height: 1.7, scale: @scale},
      %{creature: 62_289, at: {13.0, -31.0}, height: 0.2, scale: @scale}
    ],
    calls: [1_000, Film.shout_at()],
    # In GraniteGronyx.m3.
    call_ms: 1_500,
    film: Film,
    salute_at: 4_200,
    go_at: 12_800,
    kneel_at: 25_500
  }

  @doc "The stage."
  def stage, do: @stage

  @impl true
  def on_signal(name, data, _ctx) when name in ["grauen", "grauen_off"] do
    cond do
      not DieGrauenLettering.here?(data, @stage) -> :ok
      name == "grauen" -> DieGrauenLettering.start(@stage)
      true -> DieGrauenLettering.clear(@stage)
    end
  end

  def on_signal(_name, _data, _ctx), do: :ok

  @impl true
  defdelegate on_timer(timer, data, ctx), to: DieGrauenLettering
end

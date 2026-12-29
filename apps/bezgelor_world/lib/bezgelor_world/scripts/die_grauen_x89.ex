defmodule BezgelorWorld.Scripts.DieGrauenX89 do
  @moduledoc """
  "DIE GRAUEN" (`BezgelorWorld.Scripts.DieGrauenLettering`) on the platforms of Experiment X-89 in the Genetic Archives
  (world 1462), with an X-89 looking on.

  `/c script signal grauen` on the platforms starts it over, `grauen_off` ends it. Stand at their edge: the boss is in the
  middle, and fights who comes near.

  The onlooker is a Strain Mauler of Grimvault (Creature2 37969: the boss's model), made friendly and larger. (The unused
  Strain Mauler 78107 has the model too, but in a client test the client left the world with "Failure handling network
  message", 610: ServerEntityCreate, each time this show stood there.)
  The boss (49198) is out of the players' sight meanwhile and is not changed.

  All of this is designed; nothing like it was on retail.
  """
  use BezgelorWorld.Script, map: 1462

  alias BezgelorWorld.Cinematic.DieGrauenX89, as: Film
  alias BezgelorWorld.Scripts.DieGrauenLettering

  # The hexagons (PRP_GeneticArchives_StrainMaulerPlatform_001.m3) join to one flat floor at y -111.38, without a gap from
  # z -593 to -449 at x -1190 to -1105 (the collision of the client's props).
  @stage %{
    center: {-1147.05, -111.38, -525.0},
    dot: 1.5,
    row: 1.7,
    line_up: 8.0,
    ledges: [],
    wildlife: {:creature_id, 49_198},
    lamps: [],
    # The model is 9.3 m high; the boss has it at twice that.
    onlookers: [%{creature: 37_969, at: {0.0, -38.0}, height: 0.0, scale: 2.5}],
    calls: [1_000, Film.shout_at()],
    # In Strain_Mauler.m3.
    call_ms: 1_000,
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

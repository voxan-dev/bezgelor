defmodule BezgelorWorld.Scripts.DieGrauenAvatus do
  @moduledoc """
  "DIE GRAUEN" (`BezgelorWorld.Scripts.DieGrauenLettering`) in Avatus' room of the Datascape (world 1333), with Avatus
  looking on.

  `/c script signal grauen` in the room starts it over, `grauen_off` ends it. The figures line up at Avatus' feet, run
  towards the camera and write the words in front of him, and under each a light goes on as it kneels. He calls out as the
  film begins and laughs over the finished words.

  The Avatus of the show is the unused "[TEST] Avatus" (Creature2 45484: the boss's model, 27 m high, with no fight), made
  friendly, on the boss's own place in the middle of the room. (The housing decor 72448 has the model too, but wears a green
  hologram shader, CreatureActionSet 2269.) The boss (30505) is out of the players' sight meanwhile and
  is not changed: nothing of the raid runs or ends through this.

  All of this is designed; nothing like it was on retail.
  """
  use BezgelorWorld.Script, map: 1333

  alias BezgelorWorld.Cinematic.DieGrauenAvatus, as: Film
  alias BezgelorWorld.Scripts.DieGrauenLettering

  # He stands 42 m behind the words, on the middle of the platform, 0.24 m above the floor of the words (the collision of
  # PRP_Datascape_Oculus_BossPlatform_000.m3). The floor is flat out to 110 m but for the 1.2 m high rim around him at
  # 13 to 16 m; nothing hangs lower than 120 m over it.
  @onlooker 45_484
  @boss 30_505

  @stage %{
    center: {618.2, -198.9, -216.2},
    dot: 1.5,
    row: 1.7,
    line_up: 8.0,
    ledges: [],
    wildlife: {:creature_id, @boss},
    # A cone of light (Spotlight_YLW.m3, 3.3 m wide and 6 m high at scale 1) and a glowing ring on the floor
    # (HoldoutRing_01_ORA.m3, 10 m wide): from high above a figure alone is too small to read the words by.
    lamps: [{49_497, 0.5, 0.0}, {28_935, 0.17, 0.15}],
    onlookers: [%{creature: @onlooker, at: {0.0, -42.0}, height: 0.24, scale: 1.0}],
    calls: [1_000, Film.laughter_at()],
    # In Avatus.m3.
    call_ms: 1_600,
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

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

  # The middle of the platform, 0.14 m above the floor around it (the collision of
  # PRP_Datascape_Oculus_BossPlatform_000.m3). The floor is flat out to 110 m but for the 1.2 m high rim around him at
  # 13 to 16 m; nothing hangs lower than 120 m over it.
  @avatus_at {618.2, -198.66, -174.2}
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
    film: Film,
    salute_at: 4_200,
    go_at: 12_800,
    kneel_at: 25_500
  }

  # StandState 7 with Emote 67 (Default_Cast_Action_Shout, 1.6 s in Avatus.m3), and back to his own stance.
  @calling 7
  @call 67
  @call_ms 1_600
  @standing 0
  # When he calls out (ms into the film); the second with his laughter.
  @calls [1_000, Film.laughter_at()]

  @doc "The stage in the Datascape."
  def stage, do: @stage

  @doc "Where Avatus stands."
  def avatus_at, do: @avatus_at

  @impl true
  def on_signal("grauen", _data, _ctx) do
    [{:despawn, avatus()} | DieGrauenLettering.start(@stage)] ++
      [
        {:spawn, @onlooker, @avatus_at,
         tag: :avatus, yaw: 0.0, faction: 219, keep_height: true, scenery: true},
        {:set_flags, avatus(), %{invulnerable: true, passive: true, stationary: true}}
      ] ++
      Enum.flat_map(@calls, fn at ->
        at = DieGrauenLettering.load_ms() + at
        [{:timer, {:call, at}, at}, {:timer, {:quiet, at}, at + @call_ms}]
      end)
  end

  def on_signal("grauen_off", _data, _ctx),
    do: [{:despawn, avatus()} | DieGrauenLettering.clear(@stage)]

  def on_signal(_name, _data, _ctx), do: :ok

  @impl true
  def on_timer({:call, _}, _data, _ctx), do: [{:stand_state, avatus(), @calling, @call}]
  def on_timer({:quiet, _}, _data, _ctx), do: [{:stand_state, avatus(), @standing}]
  def on_timer(timer, data, ctx), do: DieGrauenLettering.on_timer(timer, data, ctx)

  defp avatus, do: {:spawned, :avatus}
end

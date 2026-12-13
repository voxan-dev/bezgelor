defmodule BezgelorWorld.Shiphand.InfestationCyclopeanTest.Spawner do
  @moduledoc false
  use BezgelorWorld.Script

  @impl true
  def on_signal(:spawn, {creature_id, position}, _ctx),
    do: [{:spawn, creature_id, position, tag: :boss, count: 1, yaw: 0.0}]

  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Shiphand.InfestationCyclopeanTest do
  @moduledoc """
  Infestation's Cyclopean Parasite (`BezgelorWorld.Scripts.InfestationCyclopean`): Divide and Conquer's three
  Spawnlings come out of its telegraphs and the boss stays in the ground until they are dead (a community tester on
  retail); Splattering Slime steps twice, 7 m each, towards its target, a landing at each step.
  """
  use BezgelorWorld.ScriptCase, async: false
  import BezgelorWorld.ShiphandHelpers

  alias BezgelorData.Instances
  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Scripts.InfestationCyclopean, as: Cyclopean

  @boss 26_833
  @spawnling 53_325
  @at {0.0, -499.0, 45.0}

  # (the boss's own binding, as the registry has it: the test zone binds only what it is given)
  defp zone do
    [{Cyclopean, args}] = Registry.lookup(:creature, @boss)
    start_zone(scripts: [{:map, :all, BezgelorWorld.Shiphand.InfestationCyclopeanTest.Spawner, nil}, {:creature, [@boss], Cyclopean, args}])
  end

  # Hurt the boss in small blows until its health is at most `fraction` of its maximum.
  defp hurt_to(zone, guid, health, fraction, blows \\ 200) do
    e = health.()

    cond do
      e.health <= e.max_health * fraction ->
        :ok

      blows == 0 ->
        flunk("the boss stays at #{e.health}/#{e.max_health}")

      true ->
        damage(zone, guid, player_guid(), max(round(e.max_health * 0.04), 1))
        Process.sleep(20)
        hurt_to(zone, guid, health, fraction, blows - 1)
    end
  end

  defp near({ax, ay, az}, {bx, by, bz}), do: abs(ax - bx) < 1.0e-6 and abs(ay - by) < 1.0e-6 and abs(az - bz) < 1.0e-6

  test "the boss runs its own module, both difficulties" do
    assert [{Cyclopean, _}] = Registry.lookup(:creature, @boss)
    assert [{Cyclopean, _}] = Registry.lookup(:creature, 69_019)

    enc = Enum.find(Instances.for_world(1232)["encounters"], &(&1["id"] == "cyclopean_parasite"))
    assert enc["script"]["module"] == "InfestationCyclopean"
  end

  test "the Spawnlings come 6 m ahead and 6 m to either side; the landings 7 and 14 m ahead" do
    # yaw 0 looks towards -z (Spell.SupportEffects, BezgelorCore.Telegraph)
    [ahead, side_a, side_b] = Cyclopean.spawnling_places({0.0, 0.0, 0.0}, 0.0)
    assert near(ahead, {0.0, 0.0, -6.0})
    assert near(side_a, {-6.0, 0.0, 0.0}) or near(side_a, {6.0, 0.0, 0.0})
    assert near(side_b, {-elem(side_a, 0), 0.0, 0.0})

    [l1, l2] = Cyclopean.slime_landings({0.0, 0.0, 0.0}, 0.0)
    assert near(l1, {0.0, 0.0, -7.0}) and near(l2, {0.0, 0.0, -14.0})
  end

  test "Divide and Conquer: three Spawnlings, the boss stays down until they are dead" do
    zone = zone()
    :ok = trigger(zone, "Spawner", :on_signal, [:spawn, {@boss, @at}])
    assert eventually(fn -> count_of(zone, @boss) == 1 end, 3_000)

    %{id: id} = Enum.find(script_list(zone), &(&1.module == Cyclopean))
    Instance.scripts(zone, {:trigger, id, :on_timer, [:burrow, nil]})

    assert eventually(fn -> alive_of(zone, @spawnling) == 3 end, 3_000)
    assert {:ok, %{burrowed: true}} = Instance.scripts(zone, {:state, id})

    # A second Divide and Conquer while they live (the boss keeping itself down) brings no more.
    Instance.scripts(zone, {:trigger, id, :on_timer, [:burrow, nil]})
    Process.sleep(1_500)
    assert alive_of(zone, @spawnling) == 3

    kill_all(zone, [@spawnling])
    assert eventually(fn -> match?({:ok, %{burrowed: false}}, Instance.scripts(zone, {:state, id})) end, 3_000)
  end

  test "Divide and Conquer comes once, when the boss's health reaches 25 %" do
    zone = zone()
    :ok = trigger(zone, "Spawner", :on_signal, [:spawn, {@boss, @at}])
    assert eventually(fn -> count_of(zone, @boss) == 1 end, 3_000)
    [boss] = creatures_of(zone, @boss, @at, 10.0)
    %{id: id} = Enum.find(script_list(zone), &(&1.module == Cyclopean))

    guid = boss.entity.guid
    health = fn -> hd(creatures_of(zone, @boss, @at, 50.0)).entity end

    # Down to half (its shield goes first): nothing yet.
    hurt_to(zone, guid, health, 0.5)
    Process.sleep(500)
    assert {:ok, %{divided: false}} = Instance.scripts(zone, {:state, id})

    hurt_to(zone, guid, health, 0.24)
    assert eventually(fn -> match?({:ok, %{divided: true}}, Instance.scripts(zone, {:state, id})) end, 3_000)
  end

  test "Splattering Slime: an invisible unit at each landing, 3.125 and 4.25 s into the cast (phases 4 and 7)" do
    zone = zone()
    :ok = trigger(zone, "Spawner", :on_signal, [:spawn, {@boss, @at}])
    assert eventually(fn -> count_of(zone, @boss) == 1 end, 3_000)
    %{id: id} = Enum.find(script_list(zone), &(&1.module == Cyclopean))

    # In the fight (its phase begins), then its third ability: Splattering Slime.
    Instance.scripts(zone, {:trigger, id, :on_enter_combat, [player_guid()]})
    assert eventually(fn -> match?({:ok, %{phase: p}} when p != nil, Instance.scripts(zone, {:state, id})) end, 3_000)
    Instance.scripts(zone, {:trigger, id, :on_timer, [{:ability, 2}, nil]})

    assert eventually(fn -> count_of(zone, 56_572) == 2 end, 9_000)
  end
end

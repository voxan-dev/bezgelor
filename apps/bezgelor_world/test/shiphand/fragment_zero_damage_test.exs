defmodule BezgelorWorld.Shiphand.FragmentZeroDamageTest.Spawner do
  @moduledoc false
  use BezgelorWorld.Script

  # A map script the test signals to spawn one hostile creature at a level.
  @impl true
  def on_signal(:spawn, {creature_id, position, level}, _ctx),
    do: [{:spawn, creature_id, position, tag: :boss, level: level, faction: 691}]

  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Shiphand.FragmentZeroDamageTest do
  @moduledoc """
  Measures the damage of Fragment Zero's bosses in a real zone instance (ScriptCase): spawn one boss, pull it,
  keep only the ability being measured, and read the player's health every 10 ms. Prints each hit; run the same
  file on two branches and compare. The player has no armor or shield, so a hit is the formula's number before
  mitigation (retail videos show "health (absorbed)": compare their sum).

      mix test test/shiphand/fragment_zero_damage_test.exs
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Script.{Encounter, Registry}
  alias BezgelorWorld.Scripts.Expedition
  alias BezgelorWorld.Shiphand.FragmentZeroDamageTest.Spawner

  @alpha 67_526
  @beta 67_527
  @delta 67_528
  @matron 69_088
  @overseer 67_522

  @hp 10_000_000
  @boss_at {0.0, 0.0, 0.0}
  @player_at {2.0, 0.0, 0.0}

  test "Prototype Alpha, Beta, Delta: Punch (auto attack; retail about 130)" do
    for boss <- [@alpha, @beta, @delta], do: measure(boss, "Punch", [], true, 8_000)
  end

  test "Prototype Alpha: Evil Eye (retail one hit of about 49 per tick)" do
    measure(@alpha, "Evil Eye", ["Evil Eye"], false, 8_000)
  end

  test "Prototype Alpha: Event Horizon (client tooltip 557)" do
    measure(@alpha, "Event Horizon", ["Event Horizon"], false, 10_000)
  end

  test "Project Matron: Scratch (auto attack; retail about 45) and Body Slam (retail about 361)" do
    measure(@matron, "Scratch", [], true, 8_000)
    measure(@matron, "Body Slam", ["Body Slam"], false, 10_000)
  end

  test "Life-Overseer: Branching Growth (retail about 193)" do
    measure(@overseer, "Branching Growth", ["Branching Growth"], false, 10_000)
  end

  test "Xenobite eggs: level and max health (retail about 70)" do
    level = hd(for {:spawn, cid, _pos, opts} <- Expedition.phase_actions(3180, 3), cid in [68_811, 68_812], do: opts[:level])
    zone = start_zone(scripts: [{:map, :all, Spawner, nil}])
    Instance.scripts(zone, {:signal_maps, :spawn, {68_811, @boss_at, level}})
    egg = eventually(fn -> List.first(creatures_of(zone, 68_811, @boss_at, 5.0)) end, 3_000)
    assert egg, "the egg did not spawn"
    IO.puts("\nXenobite Egg Small: level #{level}, #{egg.entity.max_health} health")
  end

  # -- helpers ---------------------------------------------------------------------------------------------

  # The boss's encounter spec from the instance JSON, with only the abilities in `keep`, each first after
  # 500 ms and then every 4 s, and the auto attack on or off.
  defp spec(creature_id, keep, auto?) do
    spec =
      Registry.lookup(:creature, creature_id)
      |> Enum.find_value(fn {m, s} -> if m == Encounter, do: s end) ||
        flunk("no encounter bound to #{creature_id}")

    abilities =
      spec.abilities
      |> Enum.filter(&(&1.name in keep))
      |> Enum.with_index()
      |> Enum.map(fn {a, i} -> %{a | index: i, first_ms: 500, every_ms: 4_000, jitter_ms: 0} end)

    %{spec | abilities: abilities, auto_attack: auto?, stationary: true}
  end

  # Spawn the boss, pull it, read the player's health every 10 ms for `ms`; print and return the hits.
  defp measure(creature_id, label, keep, auto?, ms) do
    spec = spec(creature_id, keep, auto?)
    zone = start_zone(scripts: [{:map, :all, Spawner, nil}, {:creature, [creature_id], Encounter, spec}])
    player = enter(zone, connection(), position: @player_at, health: @hp, luck: false, character: [level: 6])
    Instance.scripts(zone, {:signal_maps, :spawn, {creature_id, @boss_at, 6}})

    boss = eventually(fn -> List.first(creatures_of(zone, creature_id, @boss_at, 5.0)) end, 3_000)
    assert boss, "the boss did not spawn: #{inspect(script_errors(zone), limit: 3)}"
    {:ok, :damaged, _} = damage(zone, boss.entity.guid, player, 1)

    t0 = now()
    hits = sample(zone, player, health(zone, player), t0, t0 + ms, [])
    scale = spec |> Map.get(:tuning, %{}) |> Map.get("normal", %{}) |> Map.get(:damage_scale)
    report(boss.entity.name, label, scale, hits)
    assert hits != [], "#{label}: no hit in #{ms} ms"
    hits
  end

  defp sample(zone, player, last, t0, deadline, acc) do
    if now() >= deadline do
      Enum.reverse(acc)
    else
      Process.sleep(10)
      current = health(zone, player)
      acc = if current < last, do: [{now() - t0, last - current} | acc], else: acc
      sample(zone, player, current, t0, deadline, acc)
    end
  end

  defp report(name, label, scale, hits) do
    amounts = Enum.map(hits, &elem(&1, 1))
    gaps = hits |> Enum.map(&elem(&1, 0)) |> Enum.chunk_every(2, 1, :discard) |> Enum.map(fn [a, b] -> b - a end)

    IO.puts("""

    #{name} #{label} (damage_scale #{inspect(scale)}): #{length(hits)} hits, min #{Enum.min(amounts, fn -> 0 end)}, \
    max #{Enum.max(amounts, fn -> 0 end)}, mean #{mean(amounts)}, mean gap #{mean(gaps)} ms
      #{Enum.map_join(hits, "  ", fn {t, d} -> "#{t}ms:#{d}" end)}\
    """)
  end

  defp mean([]), do: 0
  defp mean(xs), do: round(Enum.sum(xs) / length(xs))

  defp health(zone, player) do
    {:ok, e} = Instance.get_entity(zone, player)
    e.health
  end

  defp now, do: System.monotonic_time(:millisecond)
end

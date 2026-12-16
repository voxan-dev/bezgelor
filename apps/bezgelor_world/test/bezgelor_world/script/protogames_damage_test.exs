defmodule BezgelorWorld.Script.ProtogamesDamageTest.Spawner do
  @moduledoc false
  use BezgelorWorld.Script

  # A map script the test signals to spawn one hostile boss at a level.
  @impl true
  def on_signal(:spawn, {creature_id, position, level}, _ctx),
    do: [{:spawn, creature_id, position, tag: :boss, level: level, faction: 691}]

  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Script.ProtogamesDamageTest do
  @moduledoc """
  Measures the auto attacks of Protogames Academy's bosses (normal, level 10) in a real zone instance
  (ScriptCase): spawn one boss with its encounter spec from the instance JSON (its `tuning`, so its
  `damage_scale` too), drop every other ability and the boss's own cycle script, pull it, and read the
  player's health every 10 ms. Prints each hit; run the same file on two branches and compare. The player has
  no armor or shield, so a hit is the formula's number before mitigation and before the 95-102 % spread.

  Expected without a damage scale (CreatureLevel x GameFormula 1266, docs/dungeons/protogames-academy.md):
  Gromka's Firebolt and Iruki's Energy Bolt about 565, Seek-N-Slaughter's Punch/Bash about 188.
  Under `damage_scale 0.08` (GitHub #169) the same hits are about 45 and 15.

      mix test test/bezgelor_world/script/protogames_damage_test.exs --include slow
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Script.{Encounter, Registry}
  alias BezgelorWorld.Script.ProtogamesDamageTest.Spawner

  @moduletag :slow

  @gromka 67_594
  @iruki 67_663
  @seek_n_slaughter 67_668
  @wrathbone 67_944

  @hp 10_000_000
  @boss_at {0.0, 0.0, 0.0}
  @player_at {2.0, 0.0, 0.0}

  test "Gromka the Flamewitch: Firebolt (auto attack; about 565 unscaled)" do
    measure(@gromka, "Firebolt", 8_000)
  end

  test "Iruki Boldbeard: Energy Bolt (auto attack; about 565 unscaled)" do
    measure(@iruki, "Energy Bolt", 8_000)
  end

  test "Seek-N-Slaughter: Punch / Bash (auto attack; about 188 unscaled)" do
    measure(@seek_n_slaughter, "Punch/Bash", 8_000)
  end

  test "Wrathbone: Smack (auto attack)" do
    measure(@wrathbone, "Smack", 8_000)
  end

  # -- helpers ---------------------------------------------------------------------------------------------

  # The boss's encounter spec from the instance JSON (whichever script it is bound to), with no abilities
  # but its auto attack, standing still.
  defp spec(creature_id) do
    spec =
      Registry.lookup(:creature, creature_id)
      |> Enum.find_value(fn {_module, s} -> if is_map(s) and Map.has_key?(s, :abilities), do: s end) ||
        flunk("no encounter bound to #{creature_id}")

    %{spec | abilities: [], stationary: true}
  end

  # Spawn the boss under the plain Encounter script, pull it, read the player's health every 10 ms for `ms`;
  # print and return the hits.
  defp measure(creature_id, label, ms) do
    spec = spec(creature_id)
    zone = start_zone(scripts: [{:map, :all, Spawner, nil}, {:creature, [creature_id], Encounter, spec}])
    player = enter(zone, connection(), position: @player_at, health: @hp, luck: false, character: [level: 10])
    Instance.scripts(zone, {:signal_maps, :spawn, {creature_id, @boss_at, 10}})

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

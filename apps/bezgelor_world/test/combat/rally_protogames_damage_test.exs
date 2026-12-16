defmodule BezgelorWorld.Combat.RallyProtogamesDamageTest.Spawner do
  @moduledoc false
  use BezgelorWorld.Script

  # A map script the test signals to spawn one hostile boss at a level.
  @impl true
  def on_signal(:spawn, {creature_id, position, level}, _ctx),
    do: [{:spawn, creature_id, position, tag: :boss, level: level, faction: 691}]

  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Combat.RallyProtogamesDamageTest do
  @moduledoc """
  Measures a player's damage in Protogames Academy (world 3173, a level 10 dungeon) alone and as
  a group plays it: the same Warrior hits Gromka the Flamewitch (level 10, her encounter spec from
  the instance JSON, auto attack only) with Relentless Strikes, and Gromka's Firebolt hits the
  Warrior. The player's health + shield is read every 10 ms. Runs:

    * a real level 10 Warrior, no rally: the reference;
    * a level 50 Warrior in a normal run without rally: entering alone through the portal
      without "Rally to Group Level";
    * the same Warrior in a rallied run: what the Group Finder makes for a normal dungeon
      (`BezgelorWorld.LevelScaling.group_finder_rally?/2`);
    * the same Warrior mentoring a level 10 group member, without rally;
    * the level 50 Warrior with level 50 gear (item level 60), without and with rally: the gear
      counts at most at power level 10 when rallied (`BezgelorWorld.ItemProperties.sum/2`).

  Each run prints its effective level, maximum health, shield, assault and support rating, every
  Relentless Strikes hit on Gromka and every Firebolt hit on the player. Nothing is asserted about
  how large a number should be: the file measures, and the comparison is in the pull request.
  Relentless Strikes is cast every 4.5 s, past its 4 s threshold window, so every cast is the
  first tap; a critical hit shows as an outlier, so compare the smallest hit.

      mix test test/combat/rally_protogames_damage_test.exs --include slow
  """
  use BezgelorWorld.ScriptCase, async: false

  import BezgelorWorld.CombatCase, only: [cast: 5, zone_state: 1, ahead: 3, set_player_health: 3]

  alias BezgelorWorld.Script.{Encounter, Registry}
  alias BezgelorWorld.Combat.RallyProtogamesDamageTest.Spawner
  alias BezgelorWorld.Zone.PlayerResources

  @moduletag :slow
  @moduletag timeout: 180_000

  @protogames 3173
  @gromka 67_594
  # Relentless Strikes, the Warrior's builder (Spell4Base).
  @relentless_strikes 18_309
  @casts 3
  @gap_ms 4_500

  # Far from the instance's own spawns.
  @player_at {-3000.0, 0.0, -3000.0}

  # Fallen Doctor's Ruthless, item level 60, required level 50 (a full set: weapon, armor, gadget,
  # implant, shield, support system).
  @gear [54_530, 54_524, 54_527, 54_525, 54_529, 54_526, 54_528, 54_531, 54_533, 54_534, 54_532]

  test "a Warrior's damage dealt and taken at Gromka: alone, rallied and mentoring" do
    results = [
      measure(1, "real level 10, no rally", level: 10),
      measure(2, "level 50, no rally (portal alone)", level: 50),
      measure(3, "level 50, rallied (Group Finder)", level: 50, rally: true),
      measure(4, "level 50, mentoring a level 10", level: 50, mentor: 10),
      measure(5, "level 50 + gear, no rally", level: 50, gear: true),
      measure(6, "level 50 + gear, rallied", level: 50, gear: true, rally: true)
    ]

    IO.puts("\nSummary (smallest hit):")

    for r <- results do
      IO.puts(
        "  #{String.pad_trailing(r.label, 36)} eff #{inspect(r.effective)}  AR #{r.assault}  " <>
          "dealt #{inspect(r.dealt_min)}  taken #{inspect(r.taken_min)}"
      )
    end

    [real_10, alone_50, rallied_50, mentoring_50, _geared, _geared_rallied] = results
    assert rallied_50.effective == 10
    assert mentoring_50.effective == 10
    assert alone_50.effective == nil
    assert real_10.effective == nil
  end

  # -- helpers ---------------------------------------------------------------------------------------------

  defp measure(n, label, opts) do
    level = Keyword.fetch!(opts, :level)
    spec = spec(@gromka)

    instance = %{kind: :dungeon, owner: nil, difficulty: 0, rally: Keyword.get(opts, :rally, false), defeated: []}

    zone =
      start_zone(
        world_id: @protogames,
        instance_id: 100 + n,
        instance: instance,
        scripts: [{:map, :all, Spawner, nil}, {:creature, [@gromka], Encounter, spec}]
      )

    character =
      [level: level] ++ if(Keyword.get(opts, :gear), do: [equipped: Enum.map(@gear, &%{item_id: &1})], else: [])

    player = enter(zone, connection(), id: 7_800 + n, position: @player_at, luck: false, character: character)

    if mentee = opts[:mentor], do: Instance.set_mentor_level(zone, player, mentee)

    effective =
      if opts[:rally] || opts[:mentor],
        do: eventually(fn -> zone_state(zone).player_info[player][:effective_level] end, 3_000),
        else: zone_state(zone).player_info[player][:effective_level]

    info = zone_state(zone).player_info[player]
    {:ok, entity} = Instance.get_entity(zone, player)
    stats = %{max_health: entity.max_health, shield: round(PlayerResources.shield_max(info))}
    assault = round(Map.get(info.properties, 35, 0.0))
    support = round(Map.get(info.properties, 36, 0.0))

    # Enough health for the whole run; the hits are read as drops.
    set_player_health(zone, player, 1_000_000)

    Instance.scripts(zone, {:signal_maps, :spawn, {@gromka, ahead(@player_at, 0.0, 3.0), 10}})
    boss = eventually(fn -> List.first(creatures_of(zone, @gromka, @player_at, 10.0)) end, 3_000)
    assert boss, "#{label}: Gromka did not spawn: #{inspect(script_errors(zone), limit: 3)}"
    boss = boss.entity.guid

    :ok =
      Instance.update_creature(zone, boss, fn c ->
        %{c | entity: %{c.entity | health: 10_000_000, max_health: 10_000_000}}
      end)

    t0 = now()

    {dealt, taken} =
      Enum.reduce(1..@casts, {[], []}, fn i, {dealt, taken} ->
        before = boss_health(zone, boss)
        cast(zone, player, @relentless_strikes, boss, i)

        hit =
          eventually(
            fn ->
              d = before - boss_health(zone, boss)
              d > 0 && d
            end,
            3_000
          )

        taken = sample(zone, player, total(zone, player), now() + @gap_ms, t0, taken)
        {if(hit, do: [hit | dealt], else: dealt), taken}
      end)

    dealt = Enum.reverse(dealt)
    taken = Enum.reverse(taken)
    taken_amounts = Enum.map(taken, &elem(&1, 1))

    IO.puts("""

    #{label}: effective level #{inspect(effective)}, max health #{stats.max_health}, shield #{stats.shield}, \
    assault #{assault}, support #{support}
      Relentless Strikes on Gromka: #{Enum.join(dealt, ", ")} (min #{inspect(Enum.min(dealt, fn -> nil end))})
      Firebolt taken (health + shield): #{Enum.map_join(taken, "  ", fn {t, d} -> "#{t}ms:#{d}" end)} \
    (min #{inspect(Enum.min(taken_amounts, fn -> nil end))})\
    """)

    %{
      label: label,
      effective: effective,
      assault: assault,
      dealt_min: Enum.min(dealt, fn -> nil end),
      taken_min: Enum.min(taken_amounts, fn -> nil end)
    }
  end

  # Gromka's encounter spec from the instance JSON, with no abilities but her auto attack, standing still.
  defp spec(creature_id) do
    spec =
      Registry.lookup(:creature, creature_id)
      |> Enum.find_value(fn {_module, s} -> if is_map(s) and Map.has_key?(s, :abilities), do: s end) ||
        flunk("no encounter bound to #{creature_id}")

    %{spec | abilities: [], stationary: true}
  end

  # The player's health + shield every 10 ms until `deadline`; each drop is a hit `{ms, amount}`.
  defp sample(zone, player, last, deadline, t0, acc) do
    if now() >= deadline do
      acc
    else
      Process.sleep(10)
      current = total(zone, player)
      acc = if current < last, do: [{now() - t0, last - current} | acc], else: acc
      sample(zone, player, current, deadline, t0, acc)
    end
  end

  defp total(zone, player) do
    info = zone_state(zone).player_info[player]
    {:ok, e} = Instance.get_entity(zone, player)
    e.health + round(PlayerResources.shield(info))
  end

  defp boss_health(zone, boss), do: Instance.get_creature(zone, boss).entity.health

  defp now, do: System.monotonic_time(:millisecond)
end

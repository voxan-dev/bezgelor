defmodule BezgelorWorld.Spell.CreatureHitLogProbeTest do
  @moduledoc """
  Diagnostic, not a regression test: for each Kel Voreth creature spell (Grond's kit and auto-attacks,
  the trash's auto-attacks) cast at a player, which packet carries the hit's result to the client:

    * `go`: a damage result inside ServerSpellGo (the client logs it with the cast's spell),
    * `announce`: ServerSpellEffectResultAnnounce (the client logs it with the cast's spell),
    * `log3`: a ServerCombatLog Damage entry (type 3), which the client logs without the spell
      ("<creature> uses Unknown on <player>").

  It prints one line per spell and asserts nothing.
  """
  use ExUnit.Case, async: true

  alias BezgelorCore.{AI, Entity}
  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Spell.{Caster, PlayerProperties, Unit}
  alias BezgelorWorld.Test.SpellPacketDecode
  alias BezgelorWorld.Zone.CreatureCombat

  @pos {100.0, 0.0, 100.0}
  @file_name "instances/ruins-of-kel-voreth.json"

  defp player do
    %{
      guid: 0x2000_0001,
      type: :player,
      entity_type: 20,
      position: @pos,
      rotation: {0.0, 0.0, 0.0},
      hit_radius: 1.0,
      faction: 167,
      level: 25,
      health: 1_000_000,
      max_health: 1_000_000,
      shield: 0,
      max_shield: 0,
      properties: PlayerProperties.base(4, 25),
      alive?: true,
      class: 4,
      race: 1,
      sex: 0,
      vitals: Map.new(0..30, &{&1, 1_000.0}),
      abilities: [],
      action_set: [],
      auras: [],
      aura_casters: [],
      absorb_pools: []
    }
  end

  # The creature 3 m in front of the player, facing it, in a normal-difficulty encounter.
  defp creature(creature_id) do
    {x, y, z} = @pos
    at = {x, y, z - 3.0}

    %{
      entity: %Entity{
        guid: 0x4000_0001,
        type: :creature,
        creature_id: creature_id,
        position: at,
        rotation: {0.0, 0.0, 0.0},
        level: 25,
        health: 100_000,
        max_health: 100_000,
        display_info: display(creature_id)
      },
      spawn_def: %{faction1: 166, faction2: 166, entity_type: 0},
      script_flags: %{difficulty: 0},
      ai: AI.new(at)
    }
    |> Unit.from_creature()
  end

  defp display(creature_id) do
    case BezgelorData.get_creature(creature_id) do
      {:ok, row} -> BezgelorData.Store.display_info_for_group(Map.get(row, :display_group_id, 0), 0.0)
      _ -> nil
    end
  end

  defp world(units) do
    counter = :counters.new(1, [])

    %{
      world_id: nil,
      units_near: fn _position, _radius -> units end,
      unit: fn guid -> Enum.find(units, &(&1.guid == guid)) end,
      random: fn
        95, 103 -> 100
        1, 10_000 -> 9_999
        lo, hi when hi <= 103 -> div(lo + hi, 2)
        _lo, hi -> hi
      end,
      effect_id: fn ->
        :counters.add(counter, 1, 1)
        :counters.get(counter, 1)
      end
    }
  end

  # Cast and run every execution: {kind, executions, actions (impacts resolved)}.
  defp run(spell4, caster, victim) do
    units = [caster, victim]
    request = %{spell4_id: spell4, target_id: victim.guid, user_initiated: false}

    case Caster.cast(Caster.new(), request, caster, 0) do
      {c, started} ->
        case for({:schedule, delay, id} <- started, do: {delay, id}) do
          [{delay, id} | _] ->
            kind = c.pending |> Map.get(id, %{}) |> Map.get(:kind)
            {n, actions} = steps(c, id, caster, delay, world(units), 0, started)
            {kind, n, resolve(actions, victim)}

          [] ->
            {:not_started, 0, started}
        end
    end
  rescue
    e -> {:error, 0, [{:error, Exception.message(e)}]}
  end

  defp steps(_c, _id, _caster, _at, _world, 20, acc), do: {20, acc}

  defp steps(c, id, caster, at, world, n, acc) do
    {c, actions} = Caster.execute(c, id, caster, at, world)

    case for({:schedule, delay, ^id} <- actions, do: delay) do
      [delay | _] when delay > 0 -> steps(c, id, caster, at + delay, world, n + 1, acc ++ actions)
      _ -> {n + 1, acc ++ actions}
    end
  end

  # The impacts' actions, each deferred hit settled as the zone does.
  defp resolve(actions, victim) do
    Enum.flat_map(actions, fn
      {:impact, _ms, _guid, landed, _blocked} = impact ->
        [impact | Enum.flat_map(landed, &settle(&1, victim))]

      action ->
        [action]
    end)
  end

  defp settle({:resolve_hit, _guid, hit}, victim), do: Caster.resolve_hit(victim, hit, now: 0)
  defp settle(action, _victim), do: [action]

  defp classify(actions, victim) do
    packets = for {kind, op, bin} <- actions, kind in [:to_all, :to_others, :to_caster], is_binary(bin), do: {op, bin}

    go =
      for {:server_spell_go, bin} <- packets,
          t <- SpellPacketDecode.go(bin).targets,
          t.unit_id == victim.guid,
          %{damage: %{adjusted: _}} <- t.effects,
          do: 1

    announce =
      for {:server_spell_effect_result_announce, bin} <- packets,
          SpellPacketDecode.effect_result_announce(bin).target_id == victim.guid,
          do: 1

    log3 =
      for {:server_combat_log, bin} <- packets, damage_to?(bin, victim.guid), do: 1

    auras = for {:add_aura, _, _} <- actions, do: 1
    errors = for {:error, m} <- actions, do: m

    %{go: length(go), announce: length(announce), log3: length(log3), auras: length(auras), errors: errors}
  end

  defp damage_to?(bin, target) do
    r = PacketReader.new(bin)

    with {:ok, 3, r} <- PacketReader.read_bits(r, 6) do
      r = Enum.reduce(1..6, r, fn _, r -> elem(PacketReader.read_uint32(r), 2) end)
      {:ok, _, r} = PacketReader.read_bits(r, 14)
      {:ok, _caster, r} = PacketReader.read_uint32(r)
      {:ok, t, _r} = PacketReader.read_uint32(r)
      t == target
    else
      _ -> false
    end
  end

  defp kel_voreth_spells do
    path = Path.join(Application.app_dir(:bezgelor_data, "priv/data"), @file_name)
    data = path |> File.read!() |> Jason.decode!()

    units =
      for key <- ["encounters", "trash"], entry <- Map.get(data, key, []) do
        id =
          case entry["creature_id"] do
            %{"normal" => n} -> n
            n when is_integer(n) -> n
            _ -> nil
          end

        own =
          entry
          |> collect_spells()
          |> Enum.uniq()

        {entry["name"], id, own}
      end

    for {name, id, own} <- units, is_integer(id) do
      {name, id, Enum.uniq(own ++ CreatureCombat.auto_attacks(id))}
    end
  end

  defp collect_spells(%{} = m) do
    Enum.flat_map(m, fn
      {k, v} when k in ["spell4_id", "cast"] and is_integer(v) -> [v]
      {"auto_attack", l} when is_list(l) -> Enum.filter(l, &is_integer/1)
      {"adds", _} -> []
      {_k, v} -> collect_spells(v)
    end)
  end

  defp collect_spells(l) when is_list(l), do: Enum.flat_map(l, &collect_spells/1)
  defp collect_spells(_), do: []

  @tag timeout: 600_000
  test "which packet carries each Kel Voreth creature hit on a player" do
    victim = player()

    lines =
      for {name, creature_id, spells} <- kel_voreth_spells(), spell4 <- spells do
        caster = creature(creature_id)
        {kind, n, actions} = run(spell4, caster, victim)
        c = classify(actions, victim)

        verdict =
          cond do
            c.log3 > 0 -> "UNKNOWN"
            c.go + c.announce > 0 -> "named"
            true -> "no hit"
          end

        "#{verdict}\t#{name} (#{creature_id}, display #{caster.display_info})\tspell #{spell4}\tkind=#{inspect(kind)} exec=#{n}" <>
          "\tgo=#{c.go} announce=#{c.announce} log3=#{c.log3} auras=#{c.auras}" <>
          if(c.errors == [], do: "", else: "\terror=#{Enum.join(c.errors, "; ")}")
      end

    IO.puts("\n=== creature hit log probe ===\n" <> Enum.join(lines, "\n") <> "\n=== end ===")
  end
end

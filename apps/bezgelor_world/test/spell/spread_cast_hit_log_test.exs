defmodule BezgelorWorld.Spell.SpreadCastHitLogTest do
  @moduledoc """
  A creature's channel or multiphase cast that hits a player when its blow lands (`Spell.HitTiming`)
  announces the hit with its cast (ServerSpellEffectResultAnnounce), as a single cast does, and keeps
  the cast open on the client until the announce is sent.

  The client takes such a hit's spell from the cast it holds (from ServerSpellStart until
  ServerSpellFinish). These hits used to go out as a plain ServerCombatLog damage entry (type 3)
  after the cast's Finish, and the client's combat log read "<creature> uses Unknown on <player>"
  (Ruins of Kel Voreth: Grond's Thrash and Headbutt, Darkwitch Gurka, the gladiators' Rampage; a
  community tester's combat log: "Grond the Corpsemaker uses Unknown on ... for 2971 Physical damage").
  """
  use ExUnit.Case, async: true

  alias BezgelorCore.{AI, Entity}
  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Spell.{Caster, PlayerProperties, Unit}
  alias BezgelorWorld.Test.SpellPacketDecode

  @pos {100.0, 0.0, 100.0}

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
      {:ok, row} ->
        BezgelorData.Store.display_info_for_group(Map.get(row, :display_group_id, 0), 0.0)

      _ ->
        nil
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

  # Cast and run every execution: {caster state, cast id, kind, actions (impacts not resolved)}.
  defp run(spell4, caster, victim) do
    units = [caster, victim]
    request = %{spell4_id: spell4, target_id: victim.guid, user_initiated: false}
    {c, started} = Caster.cast(Caster.new(), request, caster, 0)
    assert [{delay, id} | _] = for({:schedule, delay, id} <- started, do: {delay, id})
    kind = c.pending |> Map.get(id, %{}) |> Map.get(:kind)
    {c, actions} = steps(c, id, caster, delay, world(units), 0, started)
    {c, id, kind, actions}
  end

  defp steps(c, _id, _caster, _at, _world, 20, acc), do: {c, acc}

  defp steps(c, id, caster, at, world, n, acc) do
    {c, actions} = Caster.execute(c, id, caster, at, world)

    case for({:schedule, delay, ^id} <- actions, do: delay) do
      [delay | _] when delay > 0 -> steps(c, id, caster, at + delay, world, n + 1, acc ++ actions)
      _ -> {c, acc ++ actions}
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

  defp packets(actions),
    do:
      for(
        {kind, op, bin} <- actions,
        kind in [:to_all, :to_others, :to_caster],
        is_binary(bin),
        do: {op, bin}
      )

  defp announces(actions, victim) do
    for {:server_spell_effect_result_announce, bin} <- packets(actions),
        a = SpellPacketDecode.effect_result_announce(bin),
        a.target_id == victim.guid,
        do: a
  end

  defp damage_logs(actions, victim) do
    for {:server_combat_log, bin} <- packets(actions), damage_to?(bin, victim.guid), do: bin
  end

  defp finishes(actions, cast_id) do
    for {:server_spell_finish, <<^cast_id::little-32, _::binary>>} <- packets(actions),
        do: cast_id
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

  # {creature, spell}: Kel Voreth's multiphase casts whose hits read "uses Unknown".
  @spread [
    {32_534, 40_109},
    {32_534, 40_117},
    {33_049, 44_315},
    {51_068, 50_318},
    {32_614, 45_606}
  ]

  for {creature_id, spell4} <- @spread do
    test "creature #{creature_id}'s multiphase spell #{spell4} announces its hits on a player with the cast" do
      victim = player()
      {_c, cast_id, kind, actions} = run(unquote(spell4), creature(unquote(creature_id)), victim)
      assert kind == :multiphase
      settled = resolve(actions, victim)

      assert announces(settled, victim) != [],
             "no hit announced: #{inspect(Enum.map(packets(settled), &elem(&1, 0)))}"

      assert Enum.all?(announces(settled, victim), &(&1.server_unique_id == cast_id))

      assert damage_logs(settled, victim) == [],
             "a hit went out as a plain damage entry (\"uses Unknown\")"
    end
  end

  test "a multiphase cast's Finish waits for the last hit still on its way (Grond's Thrash)" do
    victim = player()
    {c, cast_id, :multiphase, actions} = run(40_109, creature(32_534), victim)

    results =
      for {:impact, _ms, _guid, landed, _blocked} <- actions,
          id <- Caster.impact_result_ids(landed),
          do: id

    assert results != [] and Enum.all?(results, &(&1 == cast_id))
    assert finishes(actions, cast_id) == [], "Finish sent with hits still on their way"

    # The zone settles each impact (`Instance.complete_impact_results/4`): only the last sends the Finish.
    {_c, sent} =
      Enum.reduce(results, {c, []}, fn id, {c, sent} ->
        {c, out} = Caster.finish_impact_result(c, id)
        {c, sent ++ [finishes(out, cast_id)]}
      end)

    assert List.last(sent) == [cast_id]
    assert Enum.all?(Enum.drop(sent, -1), &(&1 == []))
  end

  test "a multiphase cast with no hit on its way finishes at its last phase, as before" do
    victim = player()
    # (Grond's Thrash cast itself: its phases proxy the damage, and hit no one)
    {c, cast_id, :multiphase, actions} = run(37_315, creature(32_534), victim)
    assert finishes(actions, cast_id) == [cast_id]
    refute Map.has_key?(Caster.finishing(c), cast_id)
  end
end

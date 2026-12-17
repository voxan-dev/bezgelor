defmodule BezgelorWorld.Spell.CreatureHitCastOrderProbeTest.Spawner do
  @moduledoc false
  use BezgelorWorld.Script

  @impl true
  def on_signal(:spawn, {creature_id, position, level}, _ctx),
    do: [{:spawn, creature_id, position, tag: :probe, level: level, faction: 691}]

  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Spell.CreatureHitCastOrderProbeTest do
  @moduledoc """
  Diagnostic, not a regression test: a Kel Voreth creature fights a player in a real zone instance
  (its scripts bound as production binds them) for a while, and the packets the player's client gets
  are replayed through a model of the client's spell objects. The client keeps a cast (by its
  server unique id) from ServerSpellStart until ServerSpellFinish or ServerSpellInterrupted1. A hit
  it reads from a ServerSpellGo or a ServerSpellEffectResultAnnounce takes its spell from that cast;
  a ServerCombatLog damage entry (type 3) names its Spell4 itself.

  For every hit on the player the probe prints where it came from and whether the client still held
  the cast then:

      HIT go|announce|log3  caster  spell  held|AFTER_FINISH|NO_START  amount

  Run: mix test apps/bezgelor_world/test/spell/creature_hit_cast_order_probe_test.exs
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Spell.CreatureHitCastOrderProbeTest.Spawner
  alias BezgelorWorld.Test.SpellPacketDecode

  @moduletag timeout: 600_000

  @level 25
  @hp 10_000_000
  @at {0.0, 0.0, 0.0}

  # {creature id, player distance in front (m), how long (ms)}
  @creatures [
    {32_534, 6.0, 20_000},
    {32_547, 2.0, 15_000},
    {51_068, 2.0, 15_000},
    {32_606, 2.0, 15_000},
    {32_727, 2.0, 15_000},
    {32_618, 2.0, 15_000},
    {32_555, 2.0, 15_000},
    {37_110, 2.0, 15_000}
  ]

  test "where each Kel Voreth creature hit comes from, and whether the client holds its cast" do
    IO.puts("\n=== creature hit cast order probe ===")

    for {creature_id, distance, ms} <- @creatures do
      probe(creature_id, distance, ms)
    end

    IO.puts("=== end ===")
  end

  defp probe(creature_id, distance, ms) do
    scripts =
      [{:map, :all, Spawner, nil}] ++
        for {m, s} <- Registry.lookup(:creature, creature_id),
            do: {:creature, [creature_id], m, s}

    zone = start_zone(scripts: scripts)
    player_at = {0.0, 0.0, -distance}

    player =
      enter(zone, connection(),
        position: player_at,
        health: @hp,
        luck: false,
        character: [level: @level]
      )

    :ok = Instance.update_entity(zone, player, &%{&1 | health: @hp, max_health: @hp})
    Instance.scripts(zone, {:signal_maps, :spawn, {creature_id, @at, @level}})

    case eventually(fn -> List.first(creatures_of(zone, creature_id, @at, 5.0)) end, 3_000) do
      nil ->
        IO.puts("#{creature_id}: did not spawn #{inspect(script_errors(zone), limit: 3)}")

      c ->
        drain()
        {:ok, :damaged, _} = damage(zone, c.entity.guid, player, 1)
        packets = gather(System.monotonic_time(:millisecond) + ms)
        report(c.entity.name, creature_id, player, packets)
    end
  end

  defp drain do
    receive do
      {:sent, _, _, _} -> drain()
    after
      200 -> :ok
    end
  end

  defp gather(deadline) do
    left = deadline - System.monotonic_time(:millisecond)

    if left <= 0 do
      []
    else
      receive do
        {:sent, op, data, _verdict} -> [{op, data} | gather(deadline)]
      after
        left -> []
      end
    end
  end

  defp report(name, creature_id, player, packets) do
    IO.puts("\n--- #{name} (#{creature_id}): #{length(packets)} packets")

    {_, lines} =
      Enum.reduce(packets, {%{casts: %{}, ended: %{}}, []}, fn packet, {model, lines} ->
        step(packet, model, player, lines)
      end)

    lines = Enum.reverse(lines)
    Enum.each(lines, &IO.puts/1)

    summary =
      lines
      |> Enum.map(fn line ->
        line |> String.split("\t") |> then(&{Enum.at(&1, 1), Enum.at(&1, 3), Enum.at(&1, 4)})
      end)
      |> Enum.frequencies()

    IO.puts("SUMMARY #{name}: #{inspect(summary)}")
  end

  defp step({:server_spell_start, data}, model, _player, lines) do
    s = SpellPacketDecode.start(data)

    {%{model | casts: Map.put(model.casts, s.server_unique_id, {s.spell4_id, s.caster_id})},
     lines}
  end

  defp step({op, data}, model, _player, lines)
       when op in [:server_spell_finish, :server_spell_interrupted1] do
    {:ok, id, _} = PacketReader.read_uint32(PacketReader.new(data))

    case Map.pop(model.casts, id) do
      {nil, _} -> {model, lines}
      {cast, casts} -> {%{model | casts: casts, ended: Map.put(model.ended, id, cast)}, lines}
    end
  end

  defp step({:server_spell_go, data}, model, player, lines) do
    go = SpellPacketDecode.go(data)

    amounts =
      for %{unit_id: ^player, effects: effects} <- go.targets,
          %{damage: %{} = d} <- effects,
          do: Map.get(d, :adjusted, 0)

    if amounts == [],
      do: {model, lines},
      else: {model, [line("go", go.server_unique_id, model, Enum.sum(amounts)) | lines]}
  end

  defp step({:server_spell_effect_result_announce, data}, model, player, lines) do
    a = SpellPacketDecode.effect_result_announce(data)

    if a.target_id == player do
      amount = a.results |> Enum.map(&(Map.get(&1, :adjusted_damage) || 0)) |> Enum.sum()
      {model, [line("announce", a.server_unique_id, model, amount) | lines]}
    else
      {model, lines}
    end
  end

  defp step({:server_combat_log, data}, model, player, lines) do
    case log3(data) do
      {caster, ^player, spell4, amount} ->
        {model, ["HIT\tlog3\t#{caster}\t#{spell4}\tnamed_in_packet\t#{amount}" | lines]}

      _ ->
        {model, lines}
    end
  end

  defp step(_packet, model, _player, lines), do: {model, lines}

  defp line(kind, cast_id, model, amount) do
    {state, {spell4, caster}} =
      cond do
        Map.has_key?(model.casts, cast_id) -> {"held", model.casts[cast_id]}
        Map.has_key?(model.ended, cast_id) -> {"AFTER_FINISH", model.ended[cast_id]}
        true -> {"NO_START", {"?", "?"}}
      end

    "HIT\t#{kind}\t#{caster}\t#{spell4}\t#{state}\t#{amount}"
  end

  # CombatLogDamage (type 3): six uint32 amounts, 14 bits, then caster, target, Spell4 (18 bits).
  defp log3(bin) do
    r = PacketReader.new(bin)

    with {:ok, 3, r} <- PacketReader.read_bits(r, 6),
         {:ok, amount, r} <- PacketReader.read_uint32(r),
         {:ok, r} <- skip(r, 5),
         {:ok, _flags, r} <- PacketReader.read_bits(r, 14),
         {:ok, caster, r} <- PacketReader.read_uint32(r),
         {:ok, target, r} <- PacketReader.read_uint32(r),
         {:ok, spell4, _} <- PacketReader.read_bits(r, 18) do
      {caster, target, spell4, amount}
    else
      _ -> nil
    end
  end

  defp skip(r, 0), do: {:ok, r}

  defp skip(r, n) do
    {:ok, _, r} = PacketReader.read_uint32(r)
    skip(r, n - 1)
  end
end

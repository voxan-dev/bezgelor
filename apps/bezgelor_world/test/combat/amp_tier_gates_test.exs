defmodule BezgelorWorld.Combat.AmpTierGatesTest do
  @moduledoc """
  Ability tiers whose proc rows ride triggers the zone already fires (`Spell.Procs`):

    * Flame Burst Tier 4 (Spellslinger): "CDR Proc" 59598, row 142941 on trigger 10 (a cast executed), casts
      the cooldown cut 54288 for a magic attack (group 474).
    * Shield Burst Tier 8 (Warrior): the On Start 46707, row 128641 on trigger 10, casts the 3 s marker 54379
      for Bolstering Strike's shield restore or Emergency Reserves (group 568).
    * Empowering Probes Tier 8 (Medic): the tier buff 83178, row 219621 on trigger 253 (a direct heal
      Multi-Hit), casts the heal 83181 at the ally healed (heals: group 248).
    * Ripsaw Tier 8 (Warrior): the Wound 80247, row 212306 on trigger 21 (a heal taken), casts the damage
      80248 at the healer, once per 3 s.
    * Volatile Injection Tier 4 (Engineer): the tier buff 84001, row 222259 on trigger 87, casts the Empower
      83154 while Volatility is between 30 and 70 (prerequisite 38897).

  The proc auras of Flame Burst, Shield Burst and Volatile Injection come from a real zone instance (the tier
  spell put on the player as the spec does). The Wound and Empowering Probes' buff land on a unit other than their
  caster, so their auras are built from their Spell4Effects rows as `Spell.AuraEffects` builds a proc. The cast,
  heal and Multi-Heal events are fired on those auras as the zone fires them; Volatility changes as a spell's
  VitalModifier changes it.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorData.Store
  alias BezgelorWorld.Spell.{Procs, Vital}
  alias BezgelorWorld.Zone.Instance

  @moduletag timeout: 120_000

  @pos {1000.0, 10.0, 1000.0}
  @warrior 1
  @engineer 2
  @spellslinger 7
  @volatility 6

  @flame_burst_tier 59_598
  @warrior_start 46_707
  @empowering_probes_tier 83_178
  @ripsaw_wound 80_247
  @volatile_injection_tier 84_001
  @volatile_injection_buff 83_154

  # Charged Shot (group 474, a magic attack); Bolstering Strike's shield restore (group 568); Vitality
  # Burst (group 248, a heal); a creature's swing (none of them).
  @charged_shot 34_720
  @bolstering_restore 32_346
  @vitality_burst 39_223
  @yeti_swing 3_941

  @other 0x4000_0001
  @medic_guid 0x4000_0010
  @wounded_guid 0x4000_0011

  setup do
    packet_log()
    {zone, world_id} = start_zone()
    {:ok, zone: zone, world_id: world_id}
  end

  defp via({world_id, instance}), do: GenServer.whereis(Instance.via_tuple(world_id, instance))

  defp holder(ctx, id, class, spell4) do
    player = enter_player(ctx.zone, id, class: class, level: 50, position: @pos)
    send(via(ctx.zone), {:spec_auras, player, [], [spell4]})

    eventually(
      fn -> Enum.any?(Map.values(auras(ctx, player)), &(&1.spell4_id == spell4 and is_map(&1[:proc]))) end,
      5_000,
      "spell #{spell4} never put its proc on the player"
    )

    player
  end

  # A proc aura built from its Spell4Effects row as `Spell.AuraEffects` builds one, for the tier buffs that a
  # cast puts on a unit other than its caster (the Wound on the foe hit, Empowering Probes' buff).
  defp row_aura(spell4, row) do
    effect = Enum.find(Store.get_spell4_effects(spell4), &(&1.id == row))

    proc = %{
      trigger: Map.get(effect, :dataBits00, 0),
      spell4_id: Map.get(effect, :dataBits01, 0),
      chance: 1.0,
      target: Map.get(effect, :dataBits03, 0),
      cooldown_ms: Map.get(effect, :dataBits04, 0),
      times: Map.get(effect, :dataBits05, 0),
      window_at: nil,
      fired: 0,
      target_condition: Map.get(effect, :dataBits06, 0),
      filter:
        case {Map.get(effect, :dataBits07, 0), Map.get(effect, :dataBits08, 0)} do
          {0, 0} -> nil
          filter -> filter
        end,
      holder_condition: Map.get(effect, :dataBits09, 0)
    }

    %{
      1 => %{
        effect_unique_id: 1,
        spell4_id: spell4,
        effect_id: row,
        caster_guid: @other + 1,
        expires_at: nil,
        proc: proc
      }
    }
  end

  defp fire_row(auras, event, holder, spell4, now) do
    Procs.fire(auras, event, holder, @other, now,
      source: %{spell4_id: spell4, root_spell4_id: 0},
      random: fn -> 0.0 end
    )
  end

  defp info(ctx, player), do: zone_state(ctx.zone).player_info[player]
  defp auras(ctx, player), do: Map.get(info(ctx, player), :auras) || %{}
  defp has?(ctx, player, spell4), do: Enum.any?(Map.values(auras(ctx, player)), &(&1.spell4_id == spell4))
  defp ids(ctx, player), do: auras(ctx, player) |> Map.values() |> Enum.map(& &1.spell4_id) |> Enum.sort()

  defp fire(ctx, player, event, spell4, now \\ System.monotonic_time(:millisecond)) do
    {_auras, _events, casts} =
      Procs.fire(auras(ctx, player), event, player, @other, now,
        source: %{spell4_id: spell4, root_spell4_id: 0},
        random: fn -> 0.0 end
      )

    for {_caster, request} <- casts, do: {request.spell4_id, request[:target_id]}
  end

  defp set_volatility(ctx, player, value) do
    current = Vital.value(info(ctx, player), @volatility)
    GenServer.cast(via(ctx.zone), {:change_vital, player, @volatility, value - current})

    eventually(
      fn -> abs(Vital.value(info(ctx, player), @volatility) - value) < 3 end,
      3_000,
      "Volatility never reached #{value}"
    )
  end

  test "the tier rows listen; Affinity's tier row on trigger 21 still does not" do
    for {spell4, row, trigger} <- [
          {@flame_burst_tier, 142_941, 10},
          {@warrior_start, 128_641, 10},
          {@empowering_probes_tier, 219_621, 253},
          {@ripsaw_wound, 212_306, 21},
          {@volatile_injection_tier, 222_259, 87},
          {84_006, 222_267, 87}
        ] do
      assert Procs.listens?(%{spell4_id: spell4, effect_id: row, proc: %{trigger: trigger}}), "row #{row}"
    end

    refute Procs.listens?(%{spell4_id: 79_078, effect_id: 207_507, proc: %{trigger: 21}})

    assert 474 in Store.get_spell4_groups(@charged_shot)
    assert 568 in Store.get_spell4_groups(@bolstering_restore)
    assert 248 in Store.get_spell4_groups(@vitality_burst)
  end

  test "Flame Burst T4: a magic attack cast cuts the cooldown, another cast does not", ctx do
    slinger = holder(ctx, 1051, @spellslinger, @flame_burst_tier)

    assert [{54_288, _}] = fire(ctx, slinger, :spell_cast, @charged_shot)
    assert [] == fire(ctx, slinger, :spell_cast, @yeti_swing)
  end

  test "Shield Burst T8: Bolstering Strike's restore gives the marker, another cast does not", ctx do
    warrior = holder(ctx, 1052, @warrior, @warrior_start)

    assert [{54_379, _}] = fire(ctx, warrior, :spell_cast, @bolstering_restore)
    assert [] == fire(ctx, warrior, :spell_cast, @charged_shot)
  end

  test "Empowering Probes T8: a direct heal Multi-Hit heals the ally, a damage one does not" do
    auras = row_aura(@empowering_probes_tier, 219_621)
    now = System.monotonic_time(:millisecond)

    assert {_, _, [{_, %{spell4_id: 83_181, target_id: @other}}]} =
             fire_row(auras, :dealt_multi_heal, @medic_guid, @vitality_burst, now)

    assert {_, _, []} = fire_row(auras, :dealt_multi_heal, @medic_guid, @yeti_swing, now)
  end

  test "Ripsaw T8: a heal on the Wounded unit hits the healer, once in 3 s" do
    now = System.monotonic_time(:millisecond)

    {auras, _events, casts} =
      fire_row(row_aura(@ripsaw_wound, 212_306), :took_heal, @wounded_guid, @vitality_burst, now)

    assert [{_, %{spell4_id: 80_248, target_id: @other}}] = casts
    assert {_, _, []} = fire_row(auras, :took_heal, @wounded_guid, @vitality_burst, now + 1_000)
    assert {_, _, [_]} = fire_row(auras, :took_heal, @wounded_guid, @vitality_burst, now + 3_100)
  end

  test "Volatile Injection T4: the Empower between 30 and 70 Volatility, gone above", ctx do
    engineer = holder(ctx, 1055, @engineer, @volatile_injection_tier)

    set_volatility(ctx, engineer, 10)
    Process.sleep(300)
    refute has?(ctx, engineer, @volatile_injection_buff), "the Empower at 10 Volatility"

    set_volatility(ctx, engineer, 50)

    eventually(
      fn -> has?(ctx, engineer, @volatile_injection_buff) end,
      3_000,
      "no Empower (#{@volatile_injection_buff}) at 50 Volatility; auras: #{inspect(ids(ctx, engineer))}"
    )

    set_volatility(ctx, engineer, 90)

    eventually(
      fn -> not has?(ctx, engineer, @volatile_injection_buff) end,
      3_000,
      "the Empower stayed at 90 Volatility; auras: #{inspect(ids(ctx, engineer))}"
    )
  end
end

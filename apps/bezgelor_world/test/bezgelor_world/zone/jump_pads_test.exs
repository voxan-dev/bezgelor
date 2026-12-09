defmodule BezgelorWorld.Zone.JumpPadsTest do
  @moduledoc """
  The hoverboard jump pads (the ramps of the hoverboard courses): each casts the
  jump spell of its apex on a rider who crosses it, and the cast's ServerSpellGo
  carries the ForcedMove row, which the rider's own client turns into the jump
  (docs/research/2026-10-13-leap-landing.md). Behind `:jump_pads`.
  """
  use ExUnit.Case, async: false

  alias BezgelorData.Store
  alias BezgelorWorld.Spell.SupportEffects
  alias BezgelorWorld.Zone.{Creatures, SpeedPads}

  @pads %{
    15 => {82_607, [71_787, 72_040, 72_041]},
    25 => {82_606, [71_786, 72_042, 72_043]},
    50 => {82_554, [71_783, 72_044, 72_045]},
    100 => {82_854, [71_907, 72_046, 72_047]},
    200 => {82_711, [71_793, 72_048, 72_049]}
  }
  @lifty {75_869, 88_619}

  defp jump_row(spell4_id),
    do: Enum.find(Store.get_spell4_effects(spell4_id), &(&1.effectType == 3))

  defp float(bits) do
    <<value::float-32>> = <<bits::32>>
    value
  end

  test "every jump pad casts the jump of its apex" do
    for {apex, {spell, creatures}} <- @pads, creature <- creatures do
      assert %{spell4_id: ^spell, kind: "jump_pad"} = SpeedPads.record(creature)
      assert %{dataBits00: 11, dataBits06: bits} = jump_row(spell)
      assert float(bits) == apex * 1.0
    end

    {creature, spell} = @lifty
    assert %{spell4_id: ^spell, kind: "jump_pad"} = SpeedPads.record(creature)
  end

  test "the pad of the Ungala course reaches as wide as its ramp, not its 1.25 m hit radius" do
    assert SpeedPads.radius(71_786) == 4.0
  end

  test "a jump pad's ForcedMove goes out with the cast, and the server moves nothing itself" do
    caster = %{guid: 7, position: {0.0, 0.0, 0.0}, rotation: {0.0, 0.0, 0.0}, type: :player}
    target = %{unit: caster, flags: 1, effects: []}

    spells =
      Enum.map(@pads, fn {_apex, {spell, _}} -> spell end) ++ [elem(@lifty, 1)]

    for spell <- spells do
      effect = jump_row(spell)

      assert {[%{effects: [%{entry: ^effect}]}], [], []} =
               SupportEffects.apply(
                 3,
                 effect,
                 1,
                 target,
                 0,
                 %{id: spell},
                 caster,
                 [],
                 {[target], [], []}
               )
    end
  end

  test "the :jump_pads switch leaves the jump pads out and keeps the speed pads" do
    creature = fn guid, id ->
      {guid, %{entity: %{guid: guid, creature_id: id, position: {0.0, 0.0, 0.0}}}}
    end

    creatures = %{
      Creatures.new(22)
      | creatures: Map.new([creature.(1, 71_786), creature.(2, 71_695)])
    }

    ids = fn -> creatures |> SpeedPads.index() |> Enum.map(& &1.creature_id) |> Enum.sort() end

    assert ids.() == [71_695, 71_786]

    Application.put_env(:bezgelor_world, :jump_pads, false)
    on_exit(fn -> Application.delete_env(:bezgelor_world, :jump_pads) end)

    assert ids.() == [71_695]
  end
end

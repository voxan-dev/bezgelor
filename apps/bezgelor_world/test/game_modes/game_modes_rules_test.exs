defmodule BezgelorWorld.GameModesRulesTest do
  @moduledoc """
  The game mode framework (`BezgelorWorld.GameModes`): the building blocks
  (`BezgelorWorld.GameModes.Mode`), Hardcore as `config/game_modes.exs` describes it, and the
  example modes there.
  """
  use ExUnit.Case, async: false
  @moduletag :no_client_data

  alias BezgelorWorld.GameModes
  alias BezgelorWorld.GameModes.Mode

  # The shipped config's modes (Hardcore, and the commented examples' blocks).
  @shipped :bezgelor_world |> Application.compile_env(:game_modes, []) |> Keyword.get(:modes, [])

  @examples [
    slow_xp: [name: "Slow", xp_rate: 0.5],
    death_toll: [name: "Death Toll", death_xp_loss: 0.1],
    common_gear: [name: "Common Gear", max_equip_quality: 2],
    warmonger: [name: "Warmonger", open_pvp: true],
    self_found: [name: "Self-Found", forbid: [:trade, :mail_valuables, :market]]
  ]

  defmodule DoubleOnFridays do
    @moduledoc false
    use BezgelorWorld.GameMode
    def xp(amount, _reason, _character, _mode), do: amount * 2
    def allow(:group, _c, _o, _m), do: {:deny, "No groups."}
    def allow(_a, _c, _o, _m), do: :ok
  end

  setup do
    saved = Application.get_env(:bezgelor_world, :game_modes)
    put([:hardcore])

    on_exit(fn ->
      if saved == nil,
        do: Application.delete_env(:bezgelor_world, :game_modes),
        else: Application.put_env(:bezgelor_world, :game_modes, saved)
    end)

    :ok
  end

  defp put(enabled, hardcore \\ []) do
    modes =
      Keyword.update!(@shipped, :hardcore, &Keyword.merge(&1, hardcore)) ++
        @examples ++ [custom: [name: "Custom", rules: DoubleOnFridays]]

    Application.put_env(:bezgelor_world, :game_modes, enabled: enabled, modes: modes)
  end

  defp hc(extra \\ %{}), do: Map.merge(%{id: 1, game_modes: ["hardcore"], level: 2}, extra)
  defp normal, do: %{id: 2, game_modes: [], level: 2}
  defp with_modes(ids), do: %{id: 3, game_modes: ids, level: 2, faction_id: 166}

  defp death(extra),
    do:
      Map.merge(
        %{character: hc(), place: :open, way_out?: false, gm?: false, killer_type: :creature},
        extra
      )

  describe "the config" do
    test "the shipped config describes Hardcore with known blocks and offers nothing" do
      assert %Mode{name: "Hardcore", permadeath: true, forbid: [:market]} =
               Mode.new(:hardcore, @shipped[:hardcore])

      assert Enum.map(GameModes.all(), & &1.id) |> Enum.member?(:hardcore)
    end

    test "an unknown block or action is refused" do
      assert_raise ArgumentError, ~r/unknown setting/, fn -> Mode.new(:x, xp_rat: 0.5) end
      assert_raise ArgumentError, ~r/separate names/, fn -> Mode.new(:x, separate: [:guild]) end
    end

    test "check!/0 refuses an enabled id the config does not describe" do
      assert :ok = GameModes.check!()
      put([:hardcore, :hardocre])
      assert_raise ArgumentError, ~r/hardocre/, fn -> GameModes.check!() end
    end

    test "only enabled modes apply" do
      assert Enum.map(GameModes.enabled(), & &1.id) == [:hardcore]
      assert GameModes.get("HARDCORE").name == "Hardcore"
      assert GameModes.get("slow_xp") == nil
      assert [%Mode{id: :hardcore}] = GameModes.active(hc(%{game_modes: ["hardcore", "slow_xp"]}))

      put([])
      refute GameModes.any?()
      assert GameModes.active(hc()) == []
    end
  end

  describe "a run ends (permadeath)" do
    test "a hardcore death in the open world or an instance ends it, with its record" do
      assert {:end_run, %Mode{id: :hardcore}, %{"place" => "open"}} = GameModes.death(death(%{}))

      assert {:end_run, _, _} = GameModes.death(death(%{place: :instance, killer_type: nil}))
    end

    test "battlegrounds, the Stuck window, a GM's kill, a normal character and an ended run do not" do
      assert :normal = GameModes.death(death(%{place: :pvp}))
      assert :normal = GameModes.death(death(%{way_out?: true}))
      assert :normal = GameModes.death(death(%{gm?: true}))
      assert :normal = GameModes.death(death(%{character: normal()}))

      assert :normal =
               GameModes.death(
                 death(%{character: hc(%{mode_ended_at: ~U[2026-12-06 12:00:00Z]})})
               )
    end

    test "a death to a player counts unless player_kills_count is false" do
      assert {:end_run, _, _} = GameModes.death(death(%{killer_type: :player}))
      put([:hardcore], player_kills_count: false)
      assert :normal = GameModes.death(death(%{killer_type: :player}))
      assert {:end_run, _, _} = GameModes.death(death(%{killer_type: :creature}))
    end

    test "with the mode off nothing ends a run, and an ended character may enter" do
      ended = hc(%{mode_ended_at: ~U[2026-12-06 12:00:00Z], mode_ended_by: "hardcore"})
      refute GameModes.enter?(ended)
      put([])
      assert :normal = GameModes.death(death(%{}))
      assert GameModes.enter?(ended)
    end

    test "the farewell and the announcement" do
      mode = GameModes.get(:hardcore)
      assert GameModes.farewell(mode) =~ "Returning to character select in 10 seconds"

      assert GameModes.announcement(mode, %{
               name: "Vex",
               level: 7,
               place_name: "Algoroc",
               killer_name: "Cave Spider"
             }) == "Vex (level 7, Hardcore) has fallen in Algoroc, slain by Cave Spider."

      assert GameModes.announcement(mode, %{name: "Vex", level: 7}) ==
               "Vex (level 7, Hardcore) has fallen."
    end
  end

  describe "together (separate, forbid)" do
    test "Hardcore: with hardcore, normal with normal; never across; no market" do
      assert GameModes.allowed?(:trade, hc(), hc())
      assert GameModes.allowed?(:group, normal(), normal())
      assert GameModes.allowed?(:market, normal())

      assert {:deny, "Hardcore characters can only group with other Hardcore characters."} =
               GameModes.allow(:group, hc(), normal())

      assert {:deny, _} = GameModes.allow(:trade, normal(), hc())
      assert {:deny, _} = GameModes.allow(:mail_valuables, hc(), normal())
      assert {:deny, "Hardcore mode: " <> _} = GameModes.allow(:market, hc())
    end

    test "with the mode off everyone plays together" do
      put([])
      assert GameModes.allowed?(:trade, hc(), normal())
      assert GameModes.allowed?(:market, hc())
    end

    test "Self-Found forbids trade, items by mail and the market, but not groups" do
      put([:self_found])
      sf = with_modes(["self_found"])
      refute GameModes.allowed?(:trade, sf, with_modes(["self_found"]))
      refute GameModes.allowed?(:trade, normal(), sf)
      refute GameModes.allowed?(:market, sf)
      assert GameModes.allowed?(:group, sf, normal())
    end
  end

  describe "joining (join/2)" do
    test "a new character, alive and ungrouped, may choose it; modes combine" do
      assert {:ok, %Mode{id: :hardcore}} =
               GameModes.join("hardcore", %{character: normal(), grouped?: false})

      assert {:ok, _} = GameModes.join(:hardcore, %{character: %{normal() | level: 3}})
      put([:hardcore, :slow_xp])
      assert {:ok, %Mode{id: :slow_xp}} = GameModes.join("slow_xp", %{character: hc()})
      assert {:ok, _} = GameModes.join("slow_xp", %{character: normal(), grouped?: true})
    end

    test "refusals" do
      assert {:error, "This character is already Hardcore."} =
               GameModes.join("hardcore", %{character: hc()})

      assert {:error, "Only a new character" <> _} =
               GameModes.join("hardcore", %{character: %{normal() | level: 4}})

      assert {:error, "Leave your group first" <> _} =
               GameModes.join("hardcore", %{character: normal(), grouped?: true})

      assert {:error, "You cannot choose" <> _} =
               GameModes.join("hardcore", %{character: normal(), dead?: true})

      assert {:error, "This character's run" <> _} =
               GameModes.join("hardcore", %{
                 character: Map.put(normal(), :mode_ended_at, ~U[2026-12-06 12:00:00Z])
               })

      assert {:error, "There is no game mode slow_xp" <> _} =
               GameModes.join("slow_xp", %{character: normal()})
    end
  end

  test "rewards: per mode and level" do
    put([:hardcore], rewards: %{10 => [{:title, 42}], 50 => [{:credits, 100}]})
    assert [{%Mode{id: :hardcore}, 10, {:title, 42}}] = GameModes.rewards(hc(), [9, 10])
    assert GameModes.rewards(normal(), [10]) == []
    assert GameModes.rewards(hc(), [11]) == []
  end

  describe "the example blocks" do
    setup do
      put([:hardcore, :slow_xp, :death_toll, :common_gear, :warmonger, :custom])
      :ok
    end

    test "xp_rate: half the experience; others unchanged" do
      assert GameModes.xp(with_modes(["slow_xp"]), 101, 2) == 50
      assert GameModes.xp(normal(), 101, 2) == 101
    end

    test "death_xp_loss: a tenth of the level's progress, not in battlegrounds" do
      assert GameModes.death_xp_loss(with_modes(["death_toll"]), %{place: :open}) == 0.1
      assert GameModes.death_xp_loss(with_modes(["death_toll"]), %{place: :pvp}) == 0.0
      assert GameModes.death_xp_loss(normal(), %{place: :open}) == 0.0
    end

    test "max_equip_quality: grey and white only" do
      mode = GameModes.get(:common_gear)
      assert :ok = GameModes.equip_item(mode, %{}, %{quality_id: 2})
      assert {:deny, _} = GameModes.equip_item(mode, %{}, %{quality_id: 3})
      assert :ok = GameModes.equip(normal(), 1)
    end

    test "open_pvp: two of different factions may fight; never someone without it" do
      war = fn faction ->
        %{game_modes: ["warmonger"], faction_id: faction}
        |> GameModes.unit_fields()
        |> Map.put(:type, :player)
      end

      plain = Map.put(GameModes.unit_fields(normal()), :type, :player)
      assert GameModes.hostile?(war.(166), war.(167))
      refute GameModes.hostile?(war.(166), war.(166))
      refute GameModes.hostile?(plain, war.(167))
      assert BezgelorWorld.Pvp.Combat.hostile?(war.(166), war.(167))
    end

    test "rules: a module refines the blocks" do
      assert GameModes.xp(with_modes(["custom"]), 10, 2) == 20
      assert {:deny, "No groups."} = GameModes.allow(:group, with_modes(["custom"]), normal())
    end

    test "combined: Hardcore and Slow both apply" do
      both = hc(%{game_modes: ["hardcore", "slow_xp"]})
      assert GameModes.xp(both, 100, 2) == 50
      assert {:end_run, %Mode{id: :hardcore}, _} = GameModes.death(death(%{character: both}))
      refute GameModes.allowed?(:market, both)
    end
  end
end

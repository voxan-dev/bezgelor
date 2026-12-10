defmodule BezgelorWorld.GameModes.HardcoreDeathTest do
  @moduledoc """
  A death that ends a run (`BezgelorWorld.GameModes`, a hardcore death) in
  `BezgelorWorld.Zone.DeathHooks`: no dialog, no way back, the farewell line, then the
  connection is sent back to character select; and the experience a Death Toll death costs. Runs the hooks on a small zone
  state with this test as the player's connection.
  """
  use ExUnit.Case, async: false
  @moduletag :no_client_data

  require Logger

  alias BezgelorCore.Entity
  alias BezgelorWorld.Zone.DeathHooks

  @player 0x1_0000_0001
  @spider 0x2_0000_0001

  setup do
    saved = Application.get_env(:bezgelor_world, :game_modes)

    Application.put_env(:bezgelor_world, :game_modes,
      enabled: [:hardcore],
      modes: [
        hardcore: [name: "Hardcore", permadeath: true, logout_delay_ms: 50, announce: false],
        death_toll: [name: "Death Toll", death_xp_loss: 0.1]
      ]
    )

    on_exit(fn ->
      if saved == nil,
        do: Application.delete_env(:bezgelor_world, :game_modes),
        else: Application.put_env(:bezgelor_world, :game_modes, saved)
    end)

    :ok
  end

  defp state(character) do
    %{
      zone_id: 426,
      player_info: %{
        @player => %{
          character: Map.merge(%{name: "Vex", level: 4}, character),
          connection: self(),
          ghost: %{guid: nil}
        }
      },
      entities: %{
        @player => %Entity{guid: @player, type: :player, name: "Vex", level: 4, health: 0},
        @spider => %Entity{guid: @spider, type: :creature, name: "Cave Spider", creature_id: 1234}
      },
      death: %{}
    }
  end

  defp revive, do: fn _s, _g, _m, _f -> flunk("a character whose run ended must not wake") end

  defp drain do
    receive do
      {:"$gen_cast", {:send_packet, opcode, _}} -> [opcode | drain()]
    after
      100 -> []
    end
  end

  test "a hardcore death names a killer that lives in the zone's creature table" do
    s = state(%{game_modes: ["hardcore"]})
    spider = s.entities[@spider]
    s = %{s | entities: Map.delete(s.entities, @spider)}
    s = Map.put(s, :zone_creatures, %{creatures: %{@spider => %{entity: spider}}})

    # The run's end is logged at info, below the test level.
    level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: level) end)

    log = ExUnit.CaptureLog.capture_log(fn -> DeathHooks.died(s, @player, 0, @spider) end)
    assert log =~ ~s(killer "Cave Spider")
    drain()
  end

  test "a hardcore death: no dialog, the farewell line, no wake, then back to character select" do
    state = DeathHooks.died(state(%{game_modes: ["hardcore"]}), @player, 0, @spider)

    assert %{run_ended: :hardcore, options: 0} = DeathHooks.record(state, @player)

    assert state.player_info[@player].character.mode_ended_at != nil
    assert state.player_info[@player].character.mode_ended_by == "hardcore"
    sent = drain()
    assert :server_chat in sent
    refute :server_resurrection_show in sent

    # No choice brings it back, nor another player's resurrection.
    state = DeathHooks.resurrect(state, @player, 0x01, revive())
    state = DeathHooks.rez_request(state, @player, @spider, 1.0)
    assert DeathHooks.record(state, @player).caster_request == nil

    assert_receive {:death, {:run_ended_logout, @player, _} = msg}, 1_000
    DeathHooks.info(state, msg, revive())
    assert_receive {:force_logout, {:game_mode, :hardcore}}
  end

  test "a normal character's death opens the dialog" do
    state = DeathHooks.died(state(%{game_modes: []}), @player, 0, @spider)
    refute Map.has_key?(DeathHooks.record(state, @player), :run_ended)
    assert :server_resurrection_show in drain()
  end

  test "with the mode off a hardcore character dies like anyone" do
    Application.put_env(
      :bezgelor_world,
      :game_modes,
      Keyword.put(Application.get_env(:bezgelor_world, :game_modes), :enabled, [])
    )

    state = DeathHooks.died(state(%{game_modes: ["hardcore"]}), @player, 0, @spider)
    refute Map.has_key?(DeathHooks.record(state, @player), :run_ended)
    assert :server_resurrection_show in drain()
  end

  test "a GM's kill does not end a hardcore character" do
    s = put_in(state(%{game_modes: ["hardcore"]}).player_info[@player][:gm_death], true)
    s = DeathHooks.died(s, @player, 0, nil)
    refute Map.has_key?(DeathHooks.record(s, @player), :run_ended)
    refute Map.has_key?(s.player_info[@player], :gm_death)
    assert :server_resurrection_show in drain()
  end

  test "Death Toll: an ordinary death costs a tenth of the level's experience, never the level" do
    Application.put_env(
      :bezgelor_world,
      :game_modes,
      Keyword.put(Application.get_env(:bezgelor_world, :game_modes), :enabled, [:death_toll])
    )

    # The level's floor: XpPerLevel's, or 0 without the client tables.
    # The level's floor and span: XpPerLevel's, or 0 (nothing lost) without the client tables.
    floor = BezgelorWorld.Quest.Experience.min_xp_for_level(4) || 0
    tenth = div(BezgelorWorld.Zone.PlayerQuests.level_span(4), 10)
    progress = tenth * 3 + 7
    s = state(%{game_modes: ["death_toll"], total_xp: floor + progress})
    s = DeathHooks.died(s, @player, 0, @spider)
    assert s.player_info[@player].character.total_xp == floor + progress - tenth
    sent = drain()
    assert :server_resurrection_show in sent
    assert :server_chat in sent

    # Never below the level's floor.
    s = state(%{game_modes: ["death_toll"], total_xp: floor + 5})
    s = DeathHooks.died(s, @player, 0, @spider)
    assert s.player_info[@player].character.total_xp == floor + max(5 - tenth, 0)
  end
end

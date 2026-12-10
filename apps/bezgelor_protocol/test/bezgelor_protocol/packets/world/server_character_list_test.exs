defmodule BezgelorProtocol.Packets.World.ServerCharacterListTest do
  @moduledoc """
  Unit tests for ServerCharacterList. The wire format is bit-packed (NexusForever
  writes everything without byte alignment) and is checked against the real client
  in test/client_oracle/pregame_packets_test.exs; these tests cover the struct and
  `from_characters/3` mapping.
  """
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorProtocol.Packets.World.ServerCharacterList
  alias BezgelorProtocol.Packets.World.ServerCharacterList.CharacterEntry
  alias BezgelorProtocol.PacketWriter

  defp db_character(overrides \\ []) do
    Map.merge(
      %{
        id: 100,
        name: "DBChar",
        sex: 0,
        race: 1,
        class: 1,
        active_path: 2,
        faction_id: 167,
        level: 30,
        world_id: 426,
        world_zone_id: 50,
        last_online: nil,
        appearance: nil
      },
      Map.new(overrides)
    )
  end

  test "opcode/0" do
    assert ServerCharacterList.opcode() == :server_character_list
  end

  describe "write/2" do
    test "starts with the 64-bit server time, then the 32-bit character count" do
      packet = %ServerCharacterList{server_time: 1_700_000_000_000, characters: []}
      assert {:ok, writer} = ServerCharacterList.write(packet, PacketWriter.new())

      assert <<1_700_000_000_000::little-64, 0::little-32, _rest::binary>> =
               PacketWriter.to_binary(writer)
    end

    test "a character adds bytes after the count" do
      entry = %CharacterEntry{id: 7, name: "A", sex: 0, race: 1, class: 1, faction: 167, level: 1}
      empty = %ServerCharacterList{server_time: 5}
      one = %ServerCharacterList{server_time: 5, characters: [entry]}

      {:ok, w0} = ServerCharacterList.write(empty, PacketWriter.new())
      {:ok, w1} = ServerCharacterList.write(one, PacketWriter.new())
      b0 = PacketWriter.to_binary(w0)
      b1 = PacketWriter.to_binary(w1)

      assert byte_size(b1) > byte_size(b0)
      assert <<5::little-64, 1::little-32, 7::little-64, _::binary>> = b1
    end
  end

  describe "from_characters/3" do
    test "builds an entry from a database character" do
      packet = ServerCharacterList.from_characters([db_character()])

      assert packet.max_characters == 12
      assert [entry] = packet.characters
      assert entry.id == 100
      assert entry.name == "DBChar"
      assert entry.race == 1
      assert entry.faction == 167
      assert entry.path == 2
      assert entry.level == 30
      assert entry.world_id == 426
      assert entry.world_zone_id == 50
    end

    test "a character whose run a game mode ended is not locked: the client could not delete it" do
      fallen =
        db_character(
          game_modes: ["hardcore"],
          mode_ended_at: ~U[2026-12-06 12:00:00Z],
          mode_ended_by: "hardcore"
        )

      [entry] = ServerCharacterList.from_characters([fallen]).characters
      refute entry.is_locked
    end

    test "honours the maximum number of characters" do
      assert ServerCharacterList.from_characters([], 24).max_characters == 24
    end

    test "days since last login are negative (NexusForever format)" do
      yesterday = DateTime.add(DateTime.utc_now(), -86_400, :second)

      [entry] =
        ServerCharacterList.from_characters([db_character(last_online: yesterday)]).characters

      assert_in_delta entry.last_logged_out_days, -1.0, 0.01
    end

    test "a stored gear mask of -1 means everything visible (all 32 bits set)" do
      [entry] = ServerCharacterList.from_characters([db_character(gear_mask: -1)]).characters
      assert entry.gear_mask == 0xFFFFFFFF
    end

    test "gear visuals are taken from the gear option by character id" do
      gear = %ServerCharacterList.ItemVisual{slot: 2, display_id: 1500}

      packet =
        ServerCharacterList.from_characters([db_character()], 12, %{gear: %{100 => [gear]}})

      assert [%{gear: [^gear]}] = packet.characters
    end
  end
end

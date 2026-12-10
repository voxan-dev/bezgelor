defmodule BezgelorDb.GameModesTest do
  @moduledoc "The game mode columns of a character (`BezgelorDb.Characters`, BezgelorWorld.GameModes)."
  use BezgelorDb.DataCase
  @moduletag no_client_data: :database

  alias BezgelorDb.Characters
  alias BezgelorDb.Schema.Character

  setup do
    {_account, character} = account_with_character()
    {:ok, character: character}
  end

  test "a new character has no game mode and its run has not ended", %{character: character} do
    character = Characters.get_character(character.id)
    assert character.game_modes == []
    assert character.mode_data == %{}
    refute Character.mode_ended?(character)
  end

  test "join_game_mode/2 adds each mode once; modes combine", %{character: c} do
    assert {:ok, %Character{game_modes: ["hardcore"]}} =
             Characters.join_game_mode(c.id, "hardcore")

    assert {:error, :not_found} = Characters.join_game_mode(c.id, "hardcore")

    assert {:ok, %Character{game_modes: ["hardcore", "self_found"]}} =
             Characters.join_game_mode(c.id, "self_found")
  end

  test "end_mode_run/3 ends the run once, for a mode the character has, with its record", %{
    character: c
  } do
    assert {:error, :not_found} = Characters.end_mode_run(c.id, "hardcore", %{"level" => 2})
    {:ok, _} = Characters.join_game_mode(c.id, "hardcore")

    assert {:ok, %DateTime{}} =
             Characters.end_mode_run(c.id, "hardcore", %{"level" => 2, "killer_name" => "Spider"})

    assert {:error, :not_found} = Characters.end_mode_run(c.id, "hardcore", %{"level" => 3})
    assert {:error, :not_found} = Characters.join_game_mode(c.id, "self_found")

    ended = Characters.get_character(c.id)
    assert Character.mode_ended?(ended)
    assert ended.mode_ended_by == "hardcore"
    assert ended.mode_data == %{"hardcore" => %{"level" => 2, "killer_name" => "Spider"}}
  end

  test "restore_mode_run/1 brings the character back with its modes", %{character: c} do
    assert {:error, :not_found} = Characters.restore_mode_run(c.id)
    {:ok, _} = Characters.join_game_mode(c.id, "hardcore")
    {:ok, _} = Characters.end_mode_run(c.id, "hardcore", %{})

    assert {:ok, restored} = Characters.restore_mode_run(c.id)
    assert restored.game_modes == ["hardcore"]
    refute Character.mode_ended?(restored)
    assert restored.mode_ended_by == nil
  end
end

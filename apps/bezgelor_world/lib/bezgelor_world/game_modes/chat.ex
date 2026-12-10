defmodule BezgelorWorld.GameModes.Chat do
  @moduledoc """
  `/c mode` (`BezgelorWorld.GameModes`):

    * `/c mode`: the modes this server offers, and this character's;
    * `/c mode <id>`: what a mode is, and how to choose it;
    * `/c mode <id> confirm`: choose it (a new character only; it cannot be undone).

  `/c hardcore` is short for `/c mode hardcore`. Every form is a player's; a GM gives back a
  run a mode ended with `/c death restore <name>` (`BezgelorWorld.Death.Commands`, `restore/2`
  here).

  Runs in the player's connection process; returns `{packets, state}` like the other player
  commands.
  """

  require Logger

  alias BezgelorDb.Characters
  alias BezgelorWorld.GameModes
  alias BezgelorWorld.PlayerCommands
  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  @spec run([String.t()], map()) :: {[{atom(), binary()}], map()}
  def run([], state), do: reply(list(state.session_data), state)
  def run([id, "confirm" | _], state), do: confirm(id, state)
  def run([id | _], state), do: reply(about(id, state.session_data), state)

  @doc "`/c hardcore ...`: `/c mode hardcore ...`."
  @spec hardcore([String.t()], map()) :: {[{atom(), binary()}], map()}
  def hardcore(["confirm" | _], state), do: confirm("hardcore", state)
  def hardcore(_args, state), do: run(["hardcore"], state)

  defp reply(lines, state), do: {PlayerCommands.packets(lines), state}

  defp list(session) do
    character = session[:character] || %{}

    case GameModes.enabled() do
      [] ->
        ["This server offers no game modes."]

      modes ->
        names = Enum.map_join(modes, ", ", &"#{&1.id} (#{&1.name})")

        mine =
          case GameModes.active(character) do
            [] -> "This character plays the normal game."
            active -> "This character is #{Enum.map_join(active, " and ", & &1.name)}."
          end

        ["Game modes: #{names}.", mine, "Type /c mode <name> to read about one."]
    end
  end

  defp about(id, session) do
    character = session[:character] || %{}

    case GameModes.get(id) do
      nil ->
        ["There is no game mode #{id} on this server. Type /c mode for the list."]

      mode ->
        if GameModes.has?(character, mode.id) do
          mode.description ++ ["This character is #{mode.name}."]
        else
          mode.description ++
            [
              "Only a new character (level #{mode.join_max_level} or lower) can choose it, and it cannot be undone. Type /c mode #{mode.id} confirm to choose it."
            ]
        end
    end
  end

  defp confirm(id, state) do
    session = state.session_data
    character = session[:character] || %{}
    cid = session[:character_id] || Map.get(character, :id)

    facts = %{
      character: character,
      grouped?: is_integer(cid) and BezgelorWorld.Group.Manager.group_id(cid) != nil,
      dead?: dead?(session)
    }

    with {:ok, mode} <- GameModes.join(id, facts),
         {:ok, stored} <- join(cid, mode) do
      modes = stored.game_modes
      state = put_in(state.session_data[:character], Map.put(character, :game_modes, modes))
      tell_zone(session, modes)

      Logger.info(
        "[GameModes] #{Map.get(character, :name)} (#{cid}) chose #{mode.id} at level #{Map.get(character, :level)}"
      )

      :telemetry.execute([:bezgelor, :game_mode, :joined], %{count: 1}, %{
        character_id: cid,
        mode: mode.id
      })

      reply(["You are now #{mode.name}. Good luck."], state)
    else
      {:error, line} when is_binary(line) -> reply([line], state)
      {:error, _} -> reply(["You cannot choose that game mode right now."], state)
    end
  end

  defp join(cid, mode) when is_integer(cid),
    do: Characters.join_game_mode(cid, Atom.to_string(mode.id))

  defp join(_cid, _mode), do: {:error, :not_found}

  # The zone keeps its own copy of the character (trade and group read it there).
  defp tell_zone(session, modes) do
    with guid when is_integer(guid) <- session[:entity_guid],
         world_id when is_integer(world_id) <- session[:world_id] do
      ZoneInstance.character_changed({world_id, session[:instance_id] || 1}, guid, %{
        game_modes: modes
      })
    end
  end

  defp dead?(session) do
    case PlayerCommands.snapshot(session) do
      {:ok, %{dead?: dead?}} -> dead?
      _ -> false
    end
  catch
    :exit, _ -> false
  end

  @doc """
  `/c death restore <name>` (GM, `characters.revive`): give back the run a game mode ended, so
  the character may enter the world again; it keeps its modes. Such a character is always
  offline (its run's end sent it to character select), so the database is all there is to change.
  Returns lines of text for the GM.
  """
  @spec restore(String.t(), map()) :: [String.t()]
  def restore("", _session), do: ["Usage: /c death restore <character name>"]

  def restore(name, session) do
    case Characters.get_character_by_name(name) do
      nil ->
        ["No character named #{name}."]

      character ->
        case Characters.restore_mode_run(character.id) do
          {:ok, _} ->
            Logger.info(
              "[GameModes] #{character.name} (#{character.id}) restored by #{session[:character_name]}"
            )

            :telemetry.execute([:bezgelor, :game_mode, :restored], %{count: 1}, %{
              character_id: character.id
            })

            ["#{character.name} is restored and may enter the world again."]

          {:error, :not_found} ->
            ["#{character.name}'s run has not ended."]
        end
    end
  end
end

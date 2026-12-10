defmodule BezgelorWorld.GameModes do
  @moduledoc """
  Game modes: rule sets a character chooses, such as Hardcore (one life). Every mode is
  described in `config/game_modes.exs` as a name and the building blocks it uses
  (`BezgelorWorld.GameModes.Mode` lists them); this module carries the blocks out. A character
  may have several modes (`game_modes`, a list of ids); every rule of each applies, and the
  first refusal wins.

      config :bezgelor_world, :game_modes,
        enabled: [:hardcore],
        modes: [
          hardcore: [name: "Hardcore", permadeath: true, separate: [:trade, :group], ...]
        ]

  None is offered unless `enabled` names it (`GAME_MODES=hardcore` in the environment,
  `config/runtime.exs`). A mode the server stops offering stops applying: its characters play as
  normal ones, and a character whose run it ended may enter the world again. `check!/0` refuses
  to start the world with a mode it does not know or a setting it does not understand.

  ## Where the game asks

    * joining: `/c mode <id> confirm` (`BezgelorWorld.GameModes.Chat`, `join/2`)
    * character select: `enter?/1` (`BezgelorProtocol.Handler.CharacterSelectHandler`)
    * death: `death/1`, `death_xp_loss/2` (`BezgelorWorld.Zone.DeathHooks`)
    * trade, group, mail with items or credits, the exchange and the auction house:
      `allow/3` (`Trade.Server`, `Group.Core`, `Mail`, `Marketplace.Access`)
    * experience: `xp/3` (`Zone.PlayerQuests.grant_xp/3`); level rewards: `rewards/2`
    * equipping: `equip/2` (`Handler.ItemMoveHandler`)
    * player combat outside battlegrounds: `hostile?/2` (`Pvp.Combat`, `Zone.DuelHooks`)

  A new mode needs an entry in `config/game_modes.exs`; none of these places change.
  """

  require Logger

  alias BezgelorDb.Schema.Character
  alias BezgelorWorld.GameModes.Mode

  # -- the modes -----------------------------------------------------------------------------

  @doc "Every mode `config/game_modes.exs` describes, offered or not."
  @spec all() :: [Mode.t()]
  def all, do: for({id, opts} <- Keyword.get(config(), :modes, []), do: Mode.new(id, opts))

  @doc "The modes the server offers."
  @spec enabled() :: [Mode.t()]
  def enabled do
    ids = config() |> Keyword.get(:enabled, []) |> Enum.map(&to_string/1)
    Enum.filter(all(), &(Atom.to_string(&1.id) in ids))
  end

  @doc "Does the server offer any mode?"
  @spec any?() :: boolean()
  def any?, do: enabled() != []

  @doc "The offered mode with this id (a string or an atom), or nil."
  @spec get(String.t() | atom()) :: Mode.t() | nil
  def get(id) do
    id = id |> to_string() |> String.downcase()
    Enum.find(enabled(), &(Atom.to_string(&1.id) == id))
  end

  @doc """
  At start: every mode's settings are understood and every enabled id names a mode. Raises
  otherwise, so a typo does not quietly turn a mode off.
  """
  @spec check!() :: :ok
  def check! do
    known = Enum.map(all(), &Atom.to_string(&1.id))
    wanted = config() |> Keyword.get(:enabled, []) |> Enum.map(&to_string/1)

    case wanted -- known do
      [] ->
        for mode <- enabled(), do: Logger.info("[GameModes] offered: #{mode.id} (#{mode.name})")
        :ok

      unknown ->
        raise ArgumentError,
              "GAME_MODES names #{Enum.join(unknown, ", ")}, not in config/game_modes.exs (#{Enum.join(known, ", ")})"
    end
  end

  defp config, do: Application.get_env(:bezgelor_world, :game_modes, [])

  # -- a character's modes -------------------------------------------------------------------

  @doc "The offered modes this character has."
  @spec active(map() | nil) :: [Mode.t()]
  def active(character) do
    case ids(character) do
      [] -> []
      ids -> Enum.filter(enabled(), &(Atom.to_string(&1.id) in ids))
    end
  end

  @doc "Does this character have mode `id`, and does the server offer it?"
  @spec has?(map() | nil, atom() | String.t()) :: boolean()
  def has?(character, id) do
    id = to_string(id)
    id in ids(character) and get(id) != nil
  end

  defp ids(%{game_modes: ids}) when is_list(ids), do: ids
  defp ids(_), do: []

  @doc """
  Did a mode the server still offers end this character's run? It stays in the list but cannot
  enter the world.
  """
  @spec ended?(map() | nil) :: boolean()
  def ended?(character) do
    Character.mode_ended?(character || %{}) and
      get(Map.get(character, :mode_ended_by) || "") != nil
  end

  @doc "May this character enter the world (character select)?"
  @spec enter?(map() | nil) :: boolean()
  def enter?(character), do: not ended?(character)

  # -- joining -------------------------------------------------------------------------------

  @doc """
  May this character choose mode `id`? `facts`: `character`, `grouped?`, `dead?`. `{:ok, mode}`
  or `{:error, line}`.
  """
  @spec join(String.t() | atom(), map()) :: {:ok, Mode.t()} | {:error, String.t()}
  def join(id, facts) do
    character = facts[:character] || %{}
    mode = get(id)

    cond do
      mode == nil ->
        {:error, "There is no game mode #{id} on this server. Type /c mode for the list."}

      Atom.to_string(mode.id) in ids(character) ->
        {:error, "This character is already #{mode.name}."}

      Character.mode_ended?(character) ->
        {:error, "This character's run has ended."}

      facts[:dead?] == true ->
        {:error, "You cannot choose a game mode while dead."}

      (Map.get(character, :level) || 1) > mode.join_max_level ->
        {:error,
         "Only a new character can become #{mode.name} (level #{mode.join_max_level} or lower)."}

      mode.join_alone and facts[:grouped?] == true ->
        {:error, "Leave your group first: #{mode.name} characters group only with each other."}

      true ->
        with :ok <- rules(mode, :join, [facts, mode], :ok), do: {:ok, mode}
    end
  end

  # -- together ------------------------------------------------------------------------------

  @doc """
  May `character` do `action` (`:trade`, `:group`, `:mail_valuables` with `other`; `:market`
  alone)? Each offered mode either of them has is asked; the first refusal wins. `:ok` or
  `{:deny, line}`.
  """
  @spec allow(BezgelorWorld.GameMode.action(), map() | nil, map() | nil) ::
          :ok | {:deny, String.t()}
  def allow(action, character, other \\ nil) do
    mine = active(character)
    theirs = active(other)

    Enum.reduce_while(Enum.uniq(mine ++ theirs), :ok, fn mode, :ok ->
      case allow_one(mode, action, mode in mine, mode in theirs, character, other) do
        :ok -> {:cont, :ok}
        deny -> {:halt, deny}
      end
    end)
  end

  defp allow_one(mode, action, mine?, theirs?, character, other) do
    cond do
      action in mode.forbid ->
        {:deny, forbidden(mode, action)}

      action in mode.separate and other != nil and mine? != theirs? ->
        {:deny, separated(mode, action)}

      true ->
        rules(mode, :allow, [action, character || %{}, other, mode], :ok)
    end
  end

  defp forbidden(mode, :market),
    do:
      "#{mode.name} mode: this character cannot use the Commodities Exchange or the Auction House."

  defp forbidden(mode, :trade), do: "#{mode.name} mode: this character cannot trade."
  defp forbidden(mode, :group), do: "#{mode.name} mode: this character cannot join a group."

  defp forbidden(mode, :mail_valuables),
    do: "#{mode.name} mode: this character cannot send or receive items and credits by mail."

  defp separated(mode, :group),
    do: "#{mode.name} characters can only group with other #{mode.name} characters."

  defp separated(mode, :trade),
    do: "#{mode.name} characters can only trade with other #{mode.name} characters."

  defp separated(mode, _),
    do:
      "#{mode.name} characters can only send items and credits to other #{mode.name} characters."

  @doc "`allow/3` as a boolean."
  @spec allowed?(BezgelorWorld.GameMode.action(), map() | nil, map() | nil) :: boolean()
  def allowed?(action, character, other \\ nil), do: allow(action, character, other) == :ok

  # -- experience and rewards ----------------------------------------------------------------

  @doc "The experience `character` gets for `amount` earned: each of its modes in turn."
  @spec xp(map() | nil, non_neg_integer(), non_neg_integer()) :: non_neg_integer()
  def xp(character, amount, reason) do
    Enum.reduce(active(character), amount, fn mode, acc ->
      scaled = trunc(acc * mode.xp_rate)
      max(rules(mode, :xp, [scaled, reason, character, mode], scaled), 0)
    end)
  end

  @doc "What the character's modes give it for reaching each of `levels`: `[{mode, level, reward}]`."
  @spec rewards(map() | nil, [pos_integer()]) :: [{Mode.t(), pos_integer(), term()}]
  def rewards(character, levels) do
    for mode <- active(character),
        level <- levels,
        reward <- Map.get(mode.rewards, level, []),
        do: {mode, level, reward}
  end

  @doc """
  Grant `rewards/2`'s rewards to character `character_id`: titles at once, items and credits by
  mail. Runs outside the caller (a task); logs each result.
  """
  @spec grant_rewards(integer() | nil, [{Mode.t(), pos_integer(), term()}]) :: :ok
  def grant_rewards(_character_id, []), do: :ok

  def grant_rewards(character_id, rewards) when is_integer(character_id) do
    Task.start(fn ->
      for {mode, level, reward} <- rewards do
        result = grant(character_id, mode, level, reward)

        Logger.info(
          "[GameModes] #{mode.name} reward for level #{level} to character #{character_id}: #{inspect(reward)} -> #{inspect(result)}"
        )
      end
    end)

    :ok
  end

  def grant_rewards(_character_id, _rewards), do: :ok

  defp grant(cid, _mode, _level, {:title, id}),
    do: BezgelorWorld.Progress.command(cid, {:grant_title, id})

  defp grant(cid, mode, level, {:items, items}), do: reward_mail(cid, mode, level, items: items)

  defp grant(cid, mode, level, {:credits, credits}),
    do: reward_mail(cid, mode, level, credits: credits)

  defp grant(_cid, _mode, _level, other), do: {:error, {:unknown_reward, other}}

  defp reward_mail(cid, mode, level, opts) do
    BezgelorWorld.Mail.send_system(
      cid,
      [
        sender: {:name, mode.name},
        subject: "#{mode.name}: level #{level}",
        message: "Well done. Your reward for reaching level #{level} in #{mode.name} mode.",
        expires: :never,
        source: "game_mode"
      ] ++ opts
    )
  end

  # -- death ---------------------------------------------------------------------------------

  @doc """
  Does this death end the character's run? `death`: `character`, `place` (`:open`,
  `:instance`, `:pvp`), `way_out?` (the Stuck window's death), `gm?` (a GM's kill),
  `killer_type`, and for the record `level`, `world_id`, `world_zone_id`, `killer_name`,
  `killer_creature_id`. Never for a run already ended. `:normal` or `{:end_run, mode, record}`.
  """
  @spec death(map()) :: :normal | {:end_run, Mode.t(), map()}
  def death(death) do
    character = death[:character]

    if Character.mode_ended?(character || %{}) do
      :normal
    else
      Enum.find_value(active(character), :normal, fn mode ->
        case death_one(mode, death) do
          {:end_run, record} -> {:end_run, mode, record}
          _ -> nil
        end
      end)
    end
  end

  defp death_one(mode, death) do
    if mode.permadeath and counts?(mode, death),
      do: {:end_run, death_record(death)},
      else: rules(mode, :death, [death, mode], :normal)
  end

  # Battlegrounds, the Stuck window's death and a GM's kill never end a run.
  defp counts?(mode, death) do
    cond do
      death[:place] == :pvp -> false
      death[:way_out?] == true -> false
      death[:gm?] == true -> false
      death[:killer_type] == :player and not mode.player_kills_count -> false
      true -> true
    end
  end

  @doc "The record kept of an ended run (`mode_data` under the mode's id)."
  @spec death_record(map()) :: map()
  def death_record(death) do
    %{
      "level" => death[:level],
      "world_id" => death[:world_id],
      "world_zone_id" => death[:world_zone_id],
      "place" => death[:place] && to_string(death[:place]),
      "killer_type" => death[:killer_type] && to_string(death[:killer_type]),
      "killer_name" => death[:killer_name],
      "killer_creature_id" => death[:killer_creature_id]
    }
  end

  @doc "What the player reads when `mode` ended the run, before character select."
  @spec farewell(Mode.t()) :: String.t()
  def farewell(mode) do
    seconds = div(mode.logout_delay_ms, 1000)

    "You have fallen. Your #{mode.name} journey ends here. Returning to character select in #{seconds} seconds. The character stays in your list, where you can delete it."
  end

  @doc "The realm's announcement of a run `mode` ended (`death` with `name`, `level`, `place_name`, `killer_name`)."
  @spec announcement(Mode.t(), map()) :: String.t()
  def announcement(mode, death) do
    where = if is_binary(death[:place_name]), do: " in #{death[:place_name]}", else: ""
    by = if is_binary(death[:killer_name]), do: ", slain by #{death[:killer_name]}", else: ""
    "#{death[:name]} (level #{death[:level]}, #{mode.name}) has fallen#{where}#{by}."
  end

  @doc """
  The share of its current level's experience the character loses on this ordinary death:
  the largest of its modes' `death_xp_loss`. Battlegrounds, the Stuck window and a GM's kill
  cost nothing.
  """
  @spec death_xp_loss(map() | nil, map()) :: float()
  def death_xp_loss(character, death) do
    if death[:place] == :pvp or death[:way_out?] == true or death[:gm?] == true do
      0.0
    else
      active(character)
      |> Enum.map(&(&1.death_xp_loss * 1.0))
      |> Enum.max(fn -> 0.0 end)
      |> min(1.0)
      |> max(0.0)
    end
  end

  # -- items and combat ----------------------------------------------------------------------

  @doc "May the character equip Item2 `item_id`? `:ok` or `{:deny, line}`."
  @spec equip(map() | nil, non_neg_integer()) :: :ok | {:deny, String.t()}
  def equip(character, item_id) do
    case active(character) do
      [] ->
        :ok

      modes ->
        item =
          case BezgelorData.Store.get(:items, item_id) do
            {:ok, item} -> item
            :error -> %{id: item_id}
          end

        Enum.reduce_while(modes, :ok, fn mode, :ok ->
          case equip_item(mode, character, item) do
            :ok -> {:cont, :ok}
            deny -> {:halt, deny}
          end
        end)
    end
  end

  @doc "May a character of `mode` equip `item` (an Item2 row: `quality_id`, ...)?"
  @spec equip_item(Mode.t(), map() | nil, map()) :: :ok | {:deny, String.t()}
  def equip_item(%Mode{max_equip_quality: max} = mode, character, item) do
    if is_integer(max) and (Map.get(item, :quality_id) || 0) > max,
      do: {:deny, "#{mode.name} mode: this item's quality is too high to equip."},
      else: rules(mode, :equip, [character, item, mode], :ok)
  end

  @doc "Is the character always open to player combat (a mode with `open_pvp`)?"
  @spec open_pvp?(map() | nil) :: boolean()
  def open_pvp?(character), do: Enum.any?(active(character), & &1.open_pvp)

  @doc """
  The fields a player's spell unit takes from its modes (`open_pvp`, `pvp_faction`), so the
  spell pipeline can answer `hostile?/2` without the character.
  """
  @spec unit_fields(map() | nil) :: map()
  def unit_fields(character) do
    if open_pvp?(character),
      do: %{open_pvp: true, pvp_faction: Map.get(character, :faction_id)},
      else: %{}
  end

  @doc """
  May these two player units hurt each other outside a battleground or a duel? Both open to
  player combat (`unit_fields/1`), of different factions.
  """
  @spec hostile?(map(), map()) :: boolean()
  def hostile?(victim, caster) do
    Map.get(victim, :open_pvp) == true and Map.get(caster, :open_pvp) == true and
      Map.get(victim, :type) == :player and Map.get(caster, :type) == :player and
      Map.get(victim, :pvp_faction) != Map.get(caster, :pvp_faction)
  end

  # -- a mode's own rules (BezgelorWorld.GameMode) --------------------------------------------

  defp rules(%Mode{rules: nil}, _fun, _args, default), do: default
  defp rules(%Mode{rules: module}, fun, args, _default), do: apply(module, fun, args)
end

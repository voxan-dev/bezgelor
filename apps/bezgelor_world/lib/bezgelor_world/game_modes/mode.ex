defmodule BezgelorWorld.GameModes.Mode do
  @moduledoc """
  One game mode, as `config/game_modes.exs` describes it (`BezgelorWorld.GameModes`): a name
  and the building blocks it uses. Every block has a default that changes nothing, so a mode
  lists only how it differs from normal play.

  | Block | Default | What it does |
  |---|---|---|
  | `name` | the id | its name, as players read it |
  | `description` | `[]` | what it is, for `/c mode <id>` (a string or a list of chat lines) |
  | `join_max_level` | `3` | the highest level at which a character may choose it |
  | `join_alone` | `false` | a character must leave its group to choose it |
  | `permadeath` | `false` | one life: a death ends the run (not in battlegrounds and arenas, not the Stuck window's death, not a GM's kill) |
  | `player_kills_count` | `true` | with `permadeath`, whether an open-world death to a player counts |
  | `separate` | `[]` | of `:trade`, `:group`, `:mail_valuables`: only with characters of this mode |
  | `forbid` | `[]` | of `:trade`, `:group`, `:mail_valuables`, `:market`: not at all |
  | `xp_rate` | `1.0` | the share of experience it gets (GM grants excepted) |
  | `death_xp_loss` | `0.0` | the share of the whole current level's experience an ordinary death costs (never below the level's floor) |
  | `max_equip_quality` | `nil` | the highest Item2 quality it may equip (1 grey, 2 white, 3 green, ...) |
  | `open_pvp` | `false` | two characters of open-PvP modes and different factions may fight anywhere |
  | `rewards` | `%{}` | level => `[{:title, id} \\| {:items, [{item_id, count}]} \\| {:credits, n}]` |
  | `logout_delay_ms` | `10_000` | with `permadeath`, the time to read the farewell before character select |
  | `announce` | `true` | with `permadeath`, the realm hears of each ended run |
  | `rules` | `nil` | a module with rules no block covers (`BezgelorWorld.GameMode`) |
  """

  @actions [:trade, :group, :mail_valuables, :market]

  defstruct id: nil,
            name: nil,
            description: [],
            join_max_level: 3,
            join_alone: false,
            permadeath: false,
            player_kills_count: true,
            separate: [],
            forbid: [],
            xp_rate: 1.0,
            death_xp_loss: 0.0,
            max_equip_quality: nil,
            open_pvp: false,
            rewards: %{},
            logout_delay_ms: 10_000,
            announce: true,
            rules: nil

  @type t :: %__MODULE__{}

  @doc "A mode from its config entry. Raises on an unknown block or a wrong value."
  @spec new(atom(), keyword()) :: t()
  def new(id, opts) when is_atom(id) and is_list(opts) do
    known = __MODULE__.__struct__() |> Map.keys() |> List.delete(:__struct__)

    case Keyword.keys(opts) -- known do
      [] -> :ok
      unknown -> raise ArgumentError, "game mode #{id}: unknown setting #{inspect(unknown)}"
    end

    mode = struct!(__MODULE__, Keyword.merge([id: id, name: Atom.to_string(id)], opts))
    mode = %{mode | description: List.wrap(mode.description)}

    for {key, list} <- [separate: mode.separate, forbid: mode.forbid],
        action <- list,
        action not in @actions do
      raise ArgumentError,
            "game mode #{id}: #{key} names #{inspect(action)}, not one of #{inspect(@actions)}"
    end

    mode
  end
end

defmodule BezgelorWorld.GameMode do
  @moduledoc """
  Rules of a game mode that no building block covers (`BezgelorWorld.GameModes.Mode`). Most modes
  need none: they are a list of blocks in `config/game_modes.exs`. A mode that does names a module
  that `use`s this one and overrides the callbacks it needs:

      # config/game_modes.exs
      night_owl: [name: "Night Owl", rules: MyServer.NightOwl]

      defmodule MyServer.NightOwl do
        use BezgelorWorld.GameMode

        def xp(amount, _reason, _character, _mode),
          do: if(Time.utc_now().hour < 6, do: amount * 2, else: amount)
      end

  The blocks apply first; these callbacks then refine the answer. Each receives the mode
  (`BezgelorWorld.GameModes.Mode`) as its last argument.
  """

  alias BezgelorWorld.GameModes.Mode

  @typedoc "What a character does with another (`other`) or on its own (`:market`)."
  @type action :: :trade | :group | :mail_valuables | :market

  @doc "May the character choose the mode, beyond the blocks' checks? `facts`: `character`, `grouped?`, `dead?`."
  @callback join(facts :: map(), Mode.t()) :: :ok | {:error, String.t()}

  @doc "May `character` do `action` with `other` (nil for `:market`)?"
  @callback allow(action(), character :: map(), other :: map() | nil, Mode.t()) ::
              :ok | {:deny, String.t()}

  @doc "The experience for `amount` (already scaled by `xp_rate`), ExpReason `reason`."
  @callback xp(
              amount :: non_neg_integer(),
              reason :: non_neg_integer(),
              character :: map(),
              Mode.t()
            ) ::
              non_neg_integer()

  @doc "Does this death end the run (when `permadeath` did not already say so)? `{:end_run, record}` keeps `record`."
  @callback death(death :: map(), Mode.t()) :: :normal | {:end_run, map()}

  @doc "May the character equip this item (an Item2 row), beyond `max_equip_quality`?"
  @callback equip(character :: map(), item :: map(), Mode.t()) :: :ok | {:deny, String.t()}

  @optional_callbacks join: 2, allow: 4, xp: 4, death: 2, equip: 3

  defmacro __using__(_opts) do
    quote do
      @behaviour BezgelorWorld.GameMode

      @doc false
      def join(_facts, _mode), do: :ok
      @doc false
      def allow(_action, _character, _other, _mode), do: :ok
      @doc false
      def xp(amount, _reason, _character, _mode), do: amount
      @doc false
      def death(_death, _mode), do: :normal
      @doc false
      def equip(_character, _item, _mode), do: :ok

      defoverridable join: 2, allow: 4, xp: 4, death: 2, equip: 3
    end
  end
end

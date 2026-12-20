defmodule BezgelorWorld.Era do
  @moduledoc """
  Which period of WildStar's live service the server plays: the game as it was after the
  free-to-play relaunch ("Reloaded", the patch of 09/29/2015, build 1.4.0.10512), or as it was
  during the subscription period before it.

      config :bezgelor_world, :game_era, :reloaded   # the default
      config :bezgelor_world, :game_era, :pre_f2p

  The client stays build 16042 in both eras: an era changes what the server decides, not the
  client's tables. `GAME_ERA=pre_f2p` sets it when the server starts (`config/runtime.exs`).

  ## What `:pre_f2p` turns off

  Each of these came with Reloaded (patch notes 09/29/2015, "Highlights"):

    * **The in-game store** ("the new in-game store offers optional boosts, bonuses, and cosmetic
      items"): every offer is inactive, so the catalog is empty and a purchase is refused as an
      invalid offer (`BezgelorWorld.Storefront.catalog/1`, `offer/1`).
    * **OmniBits from kills** ("OmniBits, a new free currency earned alongside XP when defeating
      enemies"): `BezgelorWorld.Account.OmniBits.earn/3` drops none.
    * **Login rewards** ("Every day you log in you'll earn a new reward"): the day is not counted at
      world entry and nothing can be claimed (`BezgelorWorld.Rewards.DailyLogin`).

  ## Not covered yet

  The other Reloaded changes need more than a server rule; they are listed in
  `docs/design/game-eras.md` with what each one needs.

  The era is read on every call (`Application.get_env/3`), like the store's mode, so tests and the
  portal can change it at runtime with `put/1`.
  """

  @eras [:reloaded, :pre_f2p]

  @doc "The current era."
  @spec current() :: :reloaded | :pre_f2p
  def current do
    case Application.get_env(:bezgelor_world, :game_era, :reloaded) do
      era when era in @eras -> era
      "pre_f2p" -> :pre_f2p
      _ -> :reloaded
    end
  end

  @doc "Does the server play the subscription period (before free-to-play)?"
  @spec pre_f2p?() :: boolean()
  def pre_f2p?, do: current() == :pre_f2p

  @doc "Is the in-game store open? Not before free-to-play."
  @spec store?() :: boolean()
  def store?, do: not pre_f2p?()

  @doc "Do kills drop OmniBits? Not before free-to-play."
  @spec omnibits?() :: boolean()
  def omnibits?, do: not pre_f2p?()

  @doc "Are there daily login rewards? Not before free-to-play."
  @spec login_rewards?() :: boolean()
  def login_rewards?, do: not pre_f2p?()

  @doc "Change the era at runtime (tests and the portal); it is not persisted."
  @spec put(:reloaded | :pre_f2p) :: :ok
  def put(era) when era in @eras, do: Application.put_env(:bezgelor_world, :game_era, era)

  @doc "The eras."
  def eras, do: @eras
end

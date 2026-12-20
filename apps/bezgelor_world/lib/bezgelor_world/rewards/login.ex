defmodule BezgelorWorld.Rewards.Login do
  @moduledoc """
  What the reward systems tell the client when the player is added to a map: the reward
  tracks and the daily login state (counting today's login day). Called from
  `BezgelorWorld.Account.Login.after_player_create/1`.

  The track list needs only reads, but the daily login counts the day (a write), so a failure
  in either is logged and skipped rather than failing the world entry.
  """

  alias BezgelorWorld.Rewards.{DailyLogin, Tracks}
  alias BezgelorWorld.Storefront.LearningToShop

  require Logger

  @doc "Packets sent after ServerPlayerCreate: the reward tracks and the daily login update."
  @spec packets(map()) :: [struct()]
  def packets(%{id: character_id, account_id: account_id}) when is_integer(character_id) and is_integer(account_id) do
    ctx = %{account_id: account_id, character_id: character_id}

    safely("reward tracks", fn -> [Tracks.login_packet(ctx)] end) ++
      daily_login(account_id, character_id) ++
      safely("learning to shop", fn -> LearningToShop.world_entry(ctx_character(ctx)) end)
  end

  def packets(_character), do: []

  # Before free-to-play there were no login rewards (BezgelorWorld.Era): the day is not counted.
  defp daily_login(account_id, character_id) do
    if BezgelorWorld.Era.login_rewards?(),
      do: safely("daily login", fn -> [DailyLogin.world_entry(account_id, character_id)] end),
      else: []
  end

  defp ctx_character(ctx), do: %{id: ctx.character_id, account_id: ctx.account_id}

  defp safely(what, fun) do
    fun.()
  rescue
    error ->
      Logger.error("[Rewards] #{what} at world entry failed: #{Exception.message(error)}")
      []
  end
end

defmodule BezgelorProtocol.Handler.LogoutConfirmHandler do
  @moduledoc """
  ClientLogoutConfirm (0x00C0, no payload): the client's logout countdown
  (ServerLogoutUpdate) ran out, or the player pressed the exit window's button.
  The player leaves the world (`Connection.leave_world/1`) and is told with
  ServerLogout (`requested` 1, reason 0); the client returns to character
  select. Without a logout request pending, nothing happens.

  The server keeps the countdown: a confirm before its end is kept and carried
  out when it ends (`{:logout_due, token}`, `BezgelorProtocol.Connection`),
  unless the logout is cancelled first.
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.{Connection, PacketWriter}

  require Logger

  # The client's clock starts when the reply reaches it, so its confirm may arrive a little early.
  @early_ms 1_000

  @impl true
  def handle(_payload, state) do
    case state.session_data[:logout] do
      %{due: due, token: token} ->
        wait = due - System.monotonic_time(:millisecond)

        if wait > @early_ms do
          Process.send_after(self(), {:logout_due, token}, wait)
          {:ok, state}
        else
          finish(state)
        end

      _ ->
        {:ok, state}
    end
  end

  @doc "The confirmed logout `token` is due: carried out if it is still the pending one."
  def due(token, state) do
    case state.session_data[:logout] do
      %{token: ^token} -> finish(state)
      _ -> {:ok, state}
    end
  end

  @doc """
  The server ends the session without a request (a game mode ended the character's run, a
  hardcore death: `BezgelorWorld.GameModes`): the player leaves the world and the client returns to
  character select, as after a confirmed logout.
  """
  def force(state), do: finish(state)

  defp finish(state) do
    Logger.info("Player logout confirmed")
    state = put_in(state.session_data[:logout], nil)

    payload =
      PacketWriter.new()
      |> PacketWriter.write_bits(1, 1)
      |> PacketWriter.write_bits(0, 5)
      |> PacketWriter.flush_bits()
      |> PacketWriter.to_binary()

    {:reply_world_encrypted, :server_logout, payload, Connection.leave_world(state)}
  end
end

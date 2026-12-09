defmodule BezgelorWorld.Security.MovementLogModeTest do
  @moduledoc """
  Sicherheits-Nachweis (Befunde 2 und 4 der Analyse "Was glaubt der Server dem
  Client?").

  Die Bewegungspruefung (`BezgelorProtocol.MovementCheck`) rechnet zu jeder
  Position nach, wie weit der Spieler hoechstens gekommen sein kann. Im Standard-
  Modus `:log` schreibt sie einen Verstoss aber nur ins Log und uebernimmt die
  Position trotzdem. Dieser Test zeigt denselben unmoeglichen Sprung (500 m auf
  einmal) in beiden Modi:

    * `:log`   -> `{:ok, ...}`  (Position angenommen -> LUECKE)
    * `:reject`-> `{:reject, ...}` (Spieler wird zurueckgesetzt -> abgesichert)

  Die Absicherung ist also nur ein Umschalten in der Konfiguration. Erst ein paar
  Spielabende in `:log` laufen lassen, die `[MoveCheck]`-Zeilen pruefen, dann
  `config :bezgelor_protocol, :trust_checks, movement: [mode: :reject]` setzen.

  Ausnutzbar per Archiv? Teils ja (Geschwindigkeit/Teleport-aehnliche Spruenge
  haengen auch an Client-Werten in den Tabellen), teils braucht es einen
  Paket-Sender. Unabhaengig davon entscheidet allein der Server-Modus, ob die
  Position angenommen wird.

  Dieser Test braucht keine Client-Daten.
  """
  use ExUnit.Case, async: false

  @moduletag :no_client_data

  import ExUnit.CaptureLog

  alias BezgelorProtocol.MovementCheck

  @anchor {0.0, 0.0, 0.0}
  @far_jump {500.0, 0.0, 0.0}

  defp state do
    %{session_data: %{entity: %{position: @anchor}, entity_guid: 123, character_name: "Tester"}}
  end

  setup do
    previous = Application.get_env(:bezgelor_protocol, :trust_checks)
    on_exit(fn -> Application.put_env(:bezgelor_protocol, :trust_checks, previous) end)
    :ok
  end

  defp set_mode(mode) do
    Application.put_env(:bezgelor_protocol, :trust_checks, movement: [mode: mode])
  end

  test ":log nimmt einen unmoeglichen Sprung an (Luecke)" do
    set_mode(:log)

    capture_log(fn ->
      # 500 m in einem Schritt ist weit ueber jedem Budget (Kappe ~30 m). Trotzdem {:ok}.
      assert {:ok, _state} = MovementCheck.check(state(), @far_jump, 0)
    end)
  end

  test ":reject setzt denselben Sprung zurueck (abgesichert)" do
    set_mode(:reject)

    capture_log(fn ->
      assert {:reject, new_state, packets} = MovementCheck.check(state(), @far_jump, 0)
      # Der Spieler wird an die letzte gute Position zurueckgeschickt: es gibt Pakete,
      # und die Sitzung ist bis zum Bestaetigen gesperrt (:relocating).
      assert packets != []
      assert is_integer(new_state.session_data[:relocating])
    end)
  end

  test ":off prueft gar nicht" do
    set_mode(:off)
    assert {:ok, _state} = MovementCheck.check(state(), @far_jump, 0)
  end
end

defmodule BezgelorPortalWeb.Admin.ContentSpawnsLiveTest do
  @moduledoc "The content editor's spawns page: listing, saving and deleting own spawns, permissions."
  use BezgelorPortalWeb.AdminLiveCase, async: false

  alias BezgelorData.CustomSpawns
  alias BezgelorDb.Authorization

  setup do
    dir = Path.join(System.tmp_dir!(), "content_live_#{System.unique_integer([:positive])}")
    previous_dir = Application.get_env(:bezgelor_data, :custom_dir)
    previous_on = Application.get_env(:bezgelor_portal, :content_editor)
    Application.put_env(:bezgelor_data, :custom_dir, dir)
    Application.put_env(:bezgelor_portal, :content_editor, true)

    on_exit(fn ->
      restore(:bezgelor_data, :custom_dir, previous_dir)
      restore(:bezgelor_portal, :content_editor, previous_on)
      BezgelorWorld.DesignedSpawns.reload()
      File.rm_rf(dir)
    end)

    :ok
  end

  defp restore(app, key, nil), do: Application.delete_env(app, key)
  defp restore(app, key, value), do: Application.put_env(app, key, value)

  defp audited?(admin, action),
    do: action in Enum.map(Authorization.list_audit_log(admin_id: admin.id), & &1.action)

  @tag permissions: ["content.view", "content.edit"]
  test "a new spawn is saved to the file with its basis, listed, and deleted again", %{
    conn: conn,
    admin: admin
  } do
    {:ok, view, html} = live(conn, ~p"/admin/content/spawns")
    assert html =~ "No spawns of your own yet"

    view |> element("button", "New spawn") |> render_click()

    view
    |> form("form[phx-submit=save]",
      entry: %{
        "creature_id" => "24491",
        "world_id" => "870",
        "x" => "-7663.98",
        "y" => "-942.842",
        "z" => "-683.979",
        "yaw" => "90",
        "respawn_s" => "60",
        "provenance" => "guess",
        "basis" => "A vendor for the test server"
      }
    )
    |> render_submit()

    assert {:ok, %{"spawns" => [spawn]}} = CustomSpawns.read()

    assert %{
             "world_id" => 870,
             "creature_id" => 24_491,
             "respawn_time_ms" => 60_000,
             "basis" => "A vendor for the test server"
           } = spawn

    assert [_, _, _] = spawn["position"]
    assert_in_delta hd(spawn["rotation"]), :math.pi() / 2, 0.001
    assert audited?(admin, "content.save")
    assert render(view) =~ spawn["id"]

    view |> element("button[phx-value-id=#{spawn["id"]}]", "Delete") |> render_click()
    assert {:ok, %{"spawns" => []}} = CustomSpawns.read()
    assert audited?(admin, "content.delete")
  end

  @tag permissions: ["content.view", "content.edit"]
  test "a spawn without a basis is not saved", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/admin/content/spawns")
    view |> element("button", "New spawn") |> render_click()

    html =
      view
      |> form("form[phx-submit=save]",
        entry: %{
          "creature_id" => "24491",
          "world_id" => "870",
          "x" => "1",
          "y" => "2",
          "z" => "3",
          "basis" => ""
        }
      )
      |> render_submit()

    assert html =~ "needs a basis"
    assert {:ok, %{"spawns" => []}} = CustomSpawns.read()
  end

  @tag permissions: ["content.view"]
  test "content.view alone shows the page without editing", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/admin/content/spawns")
    refute has_element?(view, "button", "New spawn")
  end

  @tag permissions: ["characters.view"]
  test "needs content.view", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/admin", flash: %{"error" => message}}}} =
             live(conn, ~p"/admin/content/spawns")

    assert message =~ "content.view"
  end
end

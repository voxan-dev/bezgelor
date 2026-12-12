fn main() {
    // Every app command is listed, so each needs an explicit permission: the main
    // window gets all of them (capabilities/main.json), the portal window — which
    // shows the server's own pages — gets only `portal_report`, added at runtime.
    tauri_build::try_build(tauri_build::Attributes::new().app_manifest(
        tauri_build::AppManifest::new().commands(&[
            "app_info",
            "get_config",
            "set_config",
            "fetch_page",
            "game_check",
            "launch_game",
            "client_info",
            "client_download",
            "client_cancel",
            "addons_scan",
            "addons_ensure_dir",
            "addons_open_dir",
            "addon_install",
            "addon_latest",
            "addon_remove_source",
            "addon_remove_folder",
            "creds_status",
            "creds_set",
            "creds_clear",
            "portal_open",
            "portal_verify",
            "portal_report",
        ]),
    ))
    .expect("failed to run tauri-build");
}

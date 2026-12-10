# Changelog

## Unreleased

- The recommended addon collection moved into this repository (`addons/`, list in
  `addons/manifest.json`); the separate WildstarAddons repository is no longer used.
- Collection addons are downloaded file by file (file list from the GitHub API, files from
  raw.githubusercontent.com, pinned to one commit) instead of as a repository archive, so an
  install fetches only the addon's own folders.
- Linux game start: `bezgelor-launcher` now gets a clean environment (the AppImage's
  PYTHONHOME, library, GTK and data paths removed, which broke umu-run/Proton), uses the server
  from `~/.config/bezgelor/linux.conf` unless another server is set in the launcher, and a refused
  start (no umu-run, client not found, no 32-bit loader …) is reported with its error instead of
  "WildStar started." The launch command runs off the UI thread.
- `bezgelor-linux.sh play`: a `/lang XX` after `--` replaces the default `/lang en` instead of
  being added as a second one.

## 2.0.0 — 2026-12-05

Rewritten with Tauri 2: one code base for Windows, Linux and macOS. Moved into the Bezgelor repository
(`tools/launcher/`) under the AGPL-3.0; the code is written anew, inspired by Octo Updater by rebasedkon.
Tested on Windows only; Linux and macOS builds are untested (see README, "Test status").

- Native installers for all three systems, built by GitHub Actions.
- Portal window inside the app (no separate process); automatic sign-in reports failures
  through a single command the server's pages may call.
- Credentials in the system credential store on every system (`keyring`).
- Website parsing with the webview's DOM parser instead of regular expressions.
- macOS (experimental): game start through Bezgelor's `wildstar-wine.sh`.
- Recommended addons from the WildstarAddons collection (`manifest.json`), installed folder by
  folder from one cached repository download.
- Portable mode (`portable.txt` next to the exe) and a portable Windows zip.
- Themes: Nexus (default), Blighthaven, Whitevale, Crimson Isle, Everstar Grove — palettes
  inspired by the zones, with live preview in Settings.
- Signing in from the launcher checks the credentials in a hidden window (shown only for a
  two-factor code); wrong credentials are reported in the sign-in form and dropped. Signing out
  updates the status line.
- Game language check: installed client languages are read from `Patch/ClientData<EN|DE|FR>`;
  languages that are not installed are greyed out in Settings, and Play explains instead of
  doing nothing.
- Fixed: links did not open (opener scope); now https links open in the default browser.
- Fixed: the portal window stayed blank and could not be closed on Windows (window created
  from a synchronous command); the status line kept a stale message in the old language.
- Same features as 1.x: game start, server status, news, release notes, Git and CurseForge
  addons, account portal, German/English/French.

## 1.0.0 — 2026-12-05

First release (Python/Tkinter), derived from Octo Updater by rebasedkon; kept in
[voxan-dev/NexusLauncher](https://github.com/voxan-dev/NexusLauncher) under the Octo Updater licence.

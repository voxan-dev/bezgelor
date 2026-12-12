# Changelog

## Unreleased

- Client download from the Internet Archive (item `wildstar_client`): only the 64-bit client, the
  game data and the chosen language packs, read by HTTP range requests from the 17 GB ZIP, each
  file checked by its CRC-32; a stopped download continues with the next missing file. Opens from
  the footer button when no client is found, or from Settings → *Download…*. 8 parallel
  connections over both storage servers of the item; the dialog shows speed and time left.
- Recommended addons are the Bezgelor Field Kit and addons in their own GitHub repositories
  (currently BezLFG), installed like any Git addon. The curated addon collection (WildstarAddons)
  is no longer offered: several of its addons contain copies of the client's own interface code.
- Linux game start: `bezgelor-launcher` now gets a clean environment (the AppImage's
  PYTHONHOME, library, GTK and data paths removed, which broke umu-run/Proton), uses the server
  from `~/.config/bezgelor/linux.conf` unless another server is set in the launcher, and a refused
  start (no umu-run, client not found, no 32-bit loader …) is reported with its error instead of
  "WildStar started." The launch command runs off the UI thread.
- `bezgelor-linux.sh play`: a `/lang XX` after `--` replaces the default `/lang en` instead of
  being added as a second one.
- Debug builds (`npm run tauri dev`) also accept `http://localhost`, `http://127.0.0.1` or
  `http://[::1]` as the server URL, so the launcher can be tested against a local development
  server; release builds stay HTTPS-only.
- macOS: the default addon folder uses the Windows user found in the Wine prefix (the macOS
  user name with plain Wine or the Game Porting Toolkit, `crossover` in CrossOver bottles)
  instead of always `crossover`.
- macOS: the output of `wildstar-wine.sh` is kept in `nexus-launcher-play.log` in the temp
  folder, and a script that exits with an error within the first seconds is reported with its
  last line instead of "WildStar started."
- The archived batch launcher is kept byte for byte (CRLF line endings).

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

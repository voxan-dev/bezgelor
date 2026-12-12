# Nexus Launcher

Launcher and addon manager for **WildStar** (client build 16042) on the
[Bezgelor](https://bezgelor.com) community server — for Windows, Linux and macOS, built with
[Tauri 2](https://tauri.app). Interface in German, English and French.

> Inspired by **[Octo Updater](https://github.com/rebasedkon/octo-updater) by rebasedkon** — the code here is
> written anew in Rust and TypeScript. Thanks to rebasedkon:
> [Ko-fi](https://ko-fi.com/rebased) · [Buy Me a Coffee](https://buymeacoffee.com/rebased).

Part of the [Bezgelor](https://github.com/jrimmer/bezgelor) repository, licensed like the rest of it under the
[GNU Affero General Public License v3.0](../../LICENSE). Not affiliated with NCSOFT or Carbine Studios.

The previous Windows batch launcher is kept in [`archive/`](archive/).

![News](docs/screenshots/news.png)

| Addons | Account |
| --- | --- |
| ![Addons](docs/screenshots/addons.png) | ![Account](docs/screenshots/account.png) |

| Settings | Themes |
| --- | --- |
| ![Settings](docs/screenshots/settings.png) | ![Themes: Nexus, Blighthaven, Whitevale, Crimson Isle, Everstar Grove](docs/screenshots/themes.png) |

## Features

- **Play** — starts WildStar with the server launcher's arguments
  (`/auth bezgelor.com /authNc bezgelor.com /lang … /patcher bezgelor.com /SettingsKey WildStar /realmDataCenterId 9`).
  WildStar64.exe needs a command line that begins with `/auth`, so:
  - **Windows:** `CreateProcessW` with the arguments only (like the server's `.bat`).
  - **Linux:** Bezgelor's own setup — `bezgelor-launcher play` (Proton-GE via umu-launcher).
  - **macOS (experimental):** Bezgelor's `wildstar-wine.sh` with CrossOver or the Game Porting
    Toolkit (untested by Bezgelor).
- **Client download:** no client yet? The launcher downloads the unmodified official client
  (1.7.8, build 16042) from the Internet Archive
  ([`wildstar_client`](https://archive.org/details/wildstar_client), `WildStar-16042.zip`).
  It reads the ZIP's directory by HTTP range requests and fetches only the 64-bit client, the
  game data and the chosen language packs (English only: about 14 GB instead of 17 GB), each file
  unpacked while it arrives and checked by its CRC-32. archive.org has no CDN and each connection
  is slow, so 8 connections fetch 16 MB pieces in parallel from both of the item's storage servers. Files already in place are checked and
  skipped, so a stopped download continues with the next missing file, and the same dialog adds
  a language or repairs an install. Settings → game folder → *Download…*, or *Game folder* in the
  footer when no client is found.
- **Server status** (players online, current release), **News** and **Release notes** from the
  website.
- **Addons:** Git (GitHub, GitLab, Codeberg, Gitea) and CurseForge by project URL (no API key;
  metadata via [CFWidget](https://www.cfwidget.com/)); update check, update all, remove;
  manually installed addons are listed. Recommended: the Bezgelor Field Kit (from the server) and
  addons in their own GitHub repositories (`RECOMMENDED_REPOS` in `src/main.ts`, currently BezLFG),
  installed like any Git addon; addon packages with several folders are installed as a whole.
- **Themes:** Nexus, Blighthaven, Whitevale, Crimson Isle, Everstar Grove (Settings).
- **Account:** sign in once in the launcher (checked in the background, no window); dashboard, characters, bug reports and account
  settings open in a portal window that signs in by itself and goes straight to the page.

## Test status

| System | Status |
| --- | --- |
| Windows 10/11 | **Tested** in daily use: game start, addons, portal sign-in, themes. |
| Linux | **Not tested on a real system.** The launcher's interface, addon installation and portal sign-in were only checked in a development container; the game start through `bezgelor-launcher` and the addon path inside the Proton prefix are untested. |
| macOS | **Not tested at all.** Built by GitHub Actions only; the game start relies on Bezgelor's `wildstar-wine.sh`, which Bezgelor itself marks as untested. |

Reports from Linux and macOS players are welcome ([issues](https://github.com/jrimmer/bezgelor/issues)).

## Install

Download from the [releases](https://github.com/jrimmer/bezgelor/releases) (tags `launcher-v*`):

| System | File |
| --- | --- |
| Windows 10/11 | `.msi` / `-setup.exe`, or **portable**: `NexusLauncher-portable-windows-x64.zip` (WebView2 is part of Windows) |
| Linux | `.AppImage`, `.deb` or `.rpm` |
| macOS | `.dmg` — unsigned: right-click the app → Open |

**Portable (Windows):** unzip anywhere and start `NexusLauncher.exe`. The `portable.txt` next to
it switches on portable mode: settings and the portal profile go to `NexusLauncherData\` beside
the exe, so the folder can be moved or copied as a whole. Saved passwords stay in the Windows
Credential Manager. A self-built `src-tauri\target\release\nexus-launcher.exe` works the same
way: copy it into a folder and add an empty `portable.txt`. On Linux the `.AppImage` is portable
anyway (portable mode works there too); on macOS the `.app` can live anywhere.

**Linux:** first run Bezgelor's Linux installer from the
[download page](https://bezgelor.com/download) (`bezgelor-linux.sh install`). The launcher reads
client folder and prefix from `~/.config/bezgelor/linux.conf`, installs addons into the prefix
(`drive_c/users/steamuser/AppData/Roaming/NCSOFT/WildStar/Addons`) and starts the game through
`bezgelor-launcher`, with the same environment a terminal start has (the AppImage's own library
and Python paths are removed first). The server is the one from `linux.conf` unless a different
server is set in the launcher. If `bezgelor-launcher` refuses to start (no umu-run, client not found,
missing 32-bit loader …), its error is shown in the launcher's log. A game language other than
English is passed as `-- /lang de`; a current `bezgelor-launcher` uses it in place of its `/lang en`
(an older one adds it after; update it by running the installer again).

**macOS:** Settings → set the path of `wildstar-wine.sh` (from a checkout of the Bezgelor
repository, `tools/macos/`), the Wine binary and the prefix/bottle.

## Security

- All network access is HTTPS-only with host allowlists; redirects must stay on HTTPS; addon
  archives are extracted without path traversal and installed by staged copy + rename.
- The password goes to the website the same way as a manual sign-in: the portal window fills in
  the site's sign-in form, which sends it over the site's TLS WebSocket. It submits only after the
  page is connected and blocks a plain browser submit, so the password never ends up in a URL.
- Saved credentials go to the system credential store (Windows Credential Manager, macOS
  Keychain, Secret Service / GNOME Keyring / KWallet on Linux); the config file holds only the
  e-mail address. Without a store, credentials last for the session.
- The portal window shows the server's own pages. It may call exactly one launcher command
  (`portal_report`, to report a failed sign-in), granted at runtime for the server's URL only.

## Development

Requirements: [Node.js](https://nodejs.org) 20+, [Rust](https://rustup.rs) (stable) and the
[Tauri prerequisites](https://tauri.app/start/prerequisites/) of your system (Windows: MSVC build
tools; Linux: `libwebkit2gtk-4.1-dev` and friends; macOS: Xcode command line tools).

```
cd tools/launcher
npm install
npm run tauri dev      # run
npm run tauri build    # installers in src-tauri/target/release/bundle/
```

Tests: `npx tsc` and `cargo test --manifest-path src-tauri/Cargo.toml`. Debug builds read the
website from local files when `NEXUS_FAKE_SITE` points to a folder with `home.html`, `news.html`
and `community_release-notes.html` (UI tests without network; not in release builds).

**Against a local server:** debug builds also accept `http://localhost:4000` (or `127.0.0.1`,
`[::1]`) as the server URL in Settings, so status, news, the portal sign-in and Play go to a
development server started with `scripts/start.sh`. Release builds accept HTTPS only.

GitHub Actions (`.github/workflows/launcher.yml` in the repository root) builds all three systems when
something under `tools/launcher/` changes, and attaches the installers to a draft release for tags `launcher-v*`
(e.g. `launcher-v2.0.0`), so launcher and server releases do not mix.

The earlier Python/Tkinter version 1.x lives on in [voxan-dev/NexusLauncher](https://github.com/voxan-dev/NexusLauncher).

## Notes

- The website has no JSON API; status, news and release notes are read from its HTML
  (`src/parse.ts`). If the site's markup changes, the parser needs an update.
- The automatic sign-in fills in the site's LiveView form (`login[email]`, `login[password]`,
  `src-tauri/src/portal.rs`). If that form changes, the script needs an update.

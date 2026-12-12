// Nexus Launcher — UI. Part of Bezgelor (AGPL-3.0). Inspired by Octo Updater by rebasedkon.
import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { open as pickDialog, ask } from "@tauri-apps/plugin-dialog";
import { openUrl } from "@tauri-apps/plugin-opener";
import { STRINGS } from "./strings";
import { parseNews, parseReleaseNotes, parseStatus, Post, Release, Run, Status } from "./parse";

// ── credit: Octo Updater by rebasedkon inspired this launcher ──
const ORIGINAL = {
  author: "rebasedkon",
  project: "https://github.com/rebasedkon/octo-updater",
  kofi: "https://ko-fi.com/rebased",
  bmac: "https://buymeacoffee.com/rebased",
};

type Tab = "news" | "notes" | "addons" | "account";

interface Info {
  version: string;
  os: "windows" | "linux" | "macos";
  data_dir: string | null;
  portable: boolean;
  default_addons_dir: string;
  addons_dir: string;
  game_dir: string;
  game_exe: string | null;
  client_langs: string[];
  bezgelor_launcher: string | null;
  server: string;
  dev: boolean;
}

interface SourceEntry {
  kind: "git" | "curseforge" | "url";
  url: string;
  title: string;
  ref: string;
  label: string;
  folders: string[];
  default_name?: string;
}

interface Scan {
  dir: string;
  exists: boolean;
  installed: { folder: string; title: string; author: string | null }[];
  sources: Record<string, SourceEntry>;
}

// Recommended addons: GitHub repositories, installed like any Git addon
// (title and description from the strings table).
const RECOMMENDED_REPOS: { url: string; title: string; desc: string }[] = [
  { url: "https://github.com/voxan-dev/BezLFG", title: "rec_bezlfg", desc: "rec_bezlfg_desc" },
];

interface Src {
  kind: string;
  url: string;
  title?: string | null;
  default_name?: string | null;
}

const S = {
  lang: "en",
  tab: "news" as Tab,
  info: null as Info | null,
  config: {} as Record<string, any>,
  status: null as Status | null,
  statusFailed: false,
  news: null as Post[] | null,
  newsError: "",
  newsIdx: 0,
  notes: null as Release[] | null,
  notesError: "",
  scan: null as Scan | null,
  remote: {} as Record<string, string>,
  busy: false,
  creds: { email: null as string | null, saved: false },
  loginError: "",
  log: [] as string[],
};

// ── helpers ──────────────────────────────────────────────────────────────────

function tr(key: string, args: Record<string, string | number> = {}): string {
  const s = STRINGS[S.lang]?.[key] ?? STRINGS.en[key] ?? key;
  return s.replace(/\{(\w+)\}/g, (_, k) => (k in args ? String(args[k]) : `{${k}}`));
}

type Child = Node | string | null | undefined | false;
function h(tag: string, attrs: Record<string, any> = {}, ...children: Child[]): HTMLElement {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (v === undefined || v === null || v === false) continue;
    if (k.startsWith("on") && typeof v === "function") e.addEventListener(k.slice(2), v);
    else if (k === "class") e.className = v;
    else if (k in e && typeof v !== "string") (e as any)[k] = v;
    else e.setAttribute(k, v === true ? "" : String(v));
  }
  for (const c of children) if (c !== null && c !== undefined && c !== false) e.append(c);
  return e;
}

/** Opens an https link in the default browser (the only scheme the launcher may open). */
function openLink(url: string) {
  openUrl(url).catch((e) => log(`${url}: ${errText(e)}`, "err"));
}

function link(text: string, url: string, cls = ""): HTMLElement {
  return h("a", { class: cls, href: url, onclick: (ev: Event) => { ev.preventDefault(); openLink(url); } }, text);
}

// The footer status line: a translation key (re-translated on every render, so a
// language switch applies to it) or a plain message.
type StatusMsg = { key?: string; args?: Record<string, string | number>; text?: string; kind: "" | "ok" | "err" };
let statusMsg: StatusMsg = { key: "ready", kind: "" };

function statusText(m: StatusMsg): string {
  return m.key ? tr(m.key, m.args) : m.text ?? "";
}

function showStatus(m: StatusMsg) {
  statusMsg = m;
  S.log.push(`[${new Date().toLocaleTimeString()}] ${statusText(m)}`);
  const el = document.getElementById("statusline");
  if (el) {
    el.textContent = statusText(m);
    el.title = statusText(m);
    el.className = m.kind;
  }
}

/** Plain message (already final text, e.g. an error from the backend). */
function log(msg: string, kind: "" | "ok" | "err" = "") {
  showStatus({ text: msg, kind });
}

/** Translated message: stays in the current language after a switch. */
function logT(key: string, args: Record<string, string | number> = {}, kind: "" | "ok" | "err" = "") {
  showStatus({ key, args, kind });
}

const CLIENT_LANG_NAMES: Record<string, string> = { en: "English", de: "Deutsch", fr: "Français" };

/** The selected game language, if the client does not have it installed. */
function missingLang(): string | null {
  const lang = S.config.client_lang || "en";
  const have = S.info?.client_langs ?? [];
  return have.length && !have.includes(lang) ? lang : null;
}

function langMissingStatus(lang: string, have: string[]) {
  logT("lang_missing", {
    lang: CLIENT_LANG_NAMES[lang] ?? lang, code: lang.toUpperCase(),
    have: have.map((l) => CLIENT_LANG_NAMES[l] ?? l).join(", "),
  }, "err");
}

/** Status line after start / settings: ready, or what is missing to play. */
function gameStatus() {
  if (!S.info?.game_exe) logT("game_missing", {}, "err");
  else if (missingLang()) langMissingStatus(missingLang()!, S.info.client_langs);
  else logT("ready");
}

function progress(frac: number | null) {
  const bar = document.querySelector<HTMLElement>(".prog div");
  if (bar) bar.style.width = frac === null ? "0" : `${Math.max(0, Math.min(1, frac)) * 100}%`;
}

function errText(e: unknown): string {
  const s = String(e);
  return STRINGS.en[s] ? tr(s) : s;
}

const call = <T>(cmd: string, args?: Record<string, unknown>) => invoke<T>(cmd, args);

async function saveConfig(patch: Record<string, unknown>) {
  S.config = await call("set_config", { patch });
}

function recommended(): (Src & { desc: string })[] {
  const server = S.info?.server ?? "https://bezgelor.com";
  return [
    { kind: "url", url: `${server}/downloads/field-kit.zip`, title: tr("rec_fieldkit"), desc: tr("rec_fieldkit_desc"), default_name: "BezgelorFieldKit" },
    ...RECOMMENDED_REPOS
      .filter((r) => r.url.startsWith("https://github.com/"))
      .map((r) => ({ kind: "git", url: r.url, title: tr(r.title), desc: tr(r.desc) })),
  ];
}

function sourceKey(kind: string, url: string): string {
  let u = url.trim().replace(/\/+$/, "").toLowerCase();
  if (u.endsWith(".git")) u = u.slice(0, -4);
  return `${kind}:${u}`;
}

// ── layout ───────────────────────────────────────────────────────────────────

function render() {
  const app = document.getElementById("app")!;
  app.replaceChildren(header(), h("main", {}, body()), footer());
}

function header(): HTMLElement {
  const tabs: [Tab, string][] = [["news", tr("tab_news")], ["notes", tr("tab_notes")], ["addons", tr("tab_addons")], ["account", tr("tab_account")]];
  const st = S.status;
  let dot = "dot", text = tr("status_loading");
  if (st) {
    if (st.online && st.players !== null) {
      dot = "dot ok";
      text = st.players === 1 ? tr("status_online1") : tr("status_online", { n: st.players });
    } else {
      dot = st.online === false ? "dot err" : "dot";
      text = tr("status_off");
    }
  } else if (S.statusFailed) text = tr("status_off");
  return h("header", {},
    h("div", { class: "logo" }, h("span", { class: "a" }, "NEXUS"), h("span", { class: "b" }, "LAUNCHER")),
    h("nav", {}, ...tabs.map(([k, label]) => h("div", { class: `tab${S.tab === k ? " on" : ""}`, onclick: () => switchTab(k) }, label))),
    h("div", { class: "hstatus" },
      h("span", { class: dot }), h("b", {}, text),
      st?.release ? h("span", { class: "rel", onclick: () => switchTab("notes") }, st.release) : null),
    h("div", { class: "gear", title: tr("settings"), onclick: openSettings }, "⚙"),
  );
}

function body(): HTMLElement {
  switch (S.tab) {
    case "news": return newsPanel();
    case "notes": return notesPanel();
    case "addons": return addonsPanel();
    case "account": return accountPanel();
  }
}

function footer(): HTMLElement {
  const exe = S.info?.game_exe;
  return h("footer", {},
    h("div", { class: "left" },
      h("div", { id: "statusline", class: statusMsg.kind, title: statusText(statusMsg) }, statusText(statusMsg)),
      h("div", { class: "prog" }, h("div")),
      h("div", { class: "credits" },
        link(tr("based_on"), ORIGINAL.project), " · ", link("Ko-fi", ORIGINAL.kofi), " · ", link("Buy Me a Coffee", ORIGINAL.bmac))),
    h("button", { id: "play", class: exe ? "" : "pick", onclick: play }, exe ? tr("play") : tr("choose_game")),
  );
}

function switchTab(t: Tab) {
  S.tab = t;
  render();
  if (t === "notes" && S.notes === null && !S.notesError) loadNotes();
  if (t === "addons") refreshAddons();
}

function toolbar(title: string, reload: () => void, sitePath: string, ...extra: Child[]): HTMLElement {
  return h("div", { class: "toolbar" },
    h("h2", {}, title), ...extra,
    h("button", { onclick: reload }, tr("reload")),
    h("button", { onclick: () => openLink((S.info?.server ?? "") + sitePath) }, tr("open_site")));
}

function runNodes(rs: Run[]): Node[] {
  return rs.map((r) => {
    if (r.kind === "kit") return h("span", { class: "kit" }, r.text);
    if (r.kind === "credit") return h("span", { class: "credit" }, r.text);
    if (r.kind === "code") return h("code", {}, r.text);
    if (r.href) return link(r.text, r.href);
    return document.createTextNode(r.text);
  });
}

// ── news ─────────────────────────────────────────────────────────────────────

function newsPanel(): HTMLElement {
  const discord = S.status?.discord ?? `${S.info?.server ?? ""}/community`;
  const bar = toolbar(tr("tab_news"), () => loadNews(), "/news", link(tr("discord"), discord));
  let post: HTMLElement, list: HTMLElement;
  if (S.news === null) {
    post = h("div", { class: "msg" }, S.newsError ? tr("load_failed", { e: S.newsError }) : tr("loading"));
    list = h("div");
  } else if (!S.news.length) {
    post = h("div", { class: "msg" }, tr("no_posts"));
    list = h("div");
  } else {
    const p = S.news[Math.min(S.newsIdx, S.news.length - 1)];
    post = h("div", {},
      h("span", { class: "badge" }, p.badge), h("span", { class: "meta" }, p.dateLabel),
      h("h1", {}, p.title),
      ...p.paragraphs.map((rs) => h("p", {}, ...runNodes(rs))),
      p.link ? link(p.link.text, p.link.href) : null);
    list = h("div", {}, ...S.news.map((n, i) =>
      h("div", { class: `item${i === S.newsIdx ? " on" : ""}`, onclick: () => { S.newsIdx = i; render(); } },
        h("div", { class: "t" }, n.title), h("div", { class: "m" }, `${n.badge} · ${n.dateLabel}`))));
  }
  return h("div", { style: "display:flex;flex-direction:column;flex:1;min-height:0" }, bar,
    h("div", { class: "news" },
      h("div", { class: "post box scroll" }, post),
      h("div", { class: "list box scroll" }, list)));
}

async function loadNews() {
  S.news = null; S.newsError = "";
  if (S.tab === "news") render();
  try {
    const html = await call<string>("fetch_page", { path: "/news" });
    S.news = parseNews(html, `${S.info?.server}/news`);
    S.newsIdx = 0;
  } catch (e) {
    S.newsError = errText(e);
  }
  if (S.tab === "news") render();
}

// ── release notes ────────────────────────────────────────────────────────────

function notesPanel(): HTMLElement {
  const bar = toolbar(tr("tab_notes"), loadNotes, "/community/release-notes");
  let content: HTMLElement;
  if (S.notes === null) content = h("div", { class: "msg" }, S.notesError ? tr("load_failed", { e: S.notesError }) : tr("loading"));
  else if (!S.notes.length) content = h("div", { class: "msg" }, tr("no_posts"));
  else content = h("div", {}, ...S.notes.map((r) => {
    const head = r.version && r.version.toLowerCase() !== "update" ? tr("release", { v: r.version }) : tr("update");
    return h("div", { class: "rel-entry" },
      h("span", { class: "badge" }, head), h("span", { class: "meta" }, r.dateLabel || r.date),
      h("h2", {}, r.title),
      ...r.sections.flatMap((s) => [
        h("div", { class: `sec ${s.key}` }, s.key ? tr(`sec_${s.key}`) : s.label),
        h("ul", {}, ...s.items.map((it) => h("li", {}, ...runNodes(it)))),
      ]));
  }));
  return h("div", { style: "display:flex;flex-direction:column;flex:1;min-height:0" }, bar,
    h("div", { class: "notes box scroll" }, content));
}

async function loadNotes() {
  S.notes = null; S.notesError = "";
  if (S.tab === "notes") render();
  try {
    const html = await call<string>("fetch_page", { path: "/community/release-notes" });
    S.notes = parseReleaseNotes(html, `${S.info?.server}/community/release-notes`);
  } catch (e) {
    S.notesError = errText(e);
  }
  if (S.tab === "notes") render();
}

// ── status ───────────────────────────────────────────────────────────────────

async function loadStatus() {
  try {
    S.status = parseStatus(await call<string>("fetch_page", { path: "/" }));
    S.statusFailed = false;
  } catch {
    S.status = null;
    S.statusFailed = true;
  }
  document.querySelector("header")?.replaceWith(header());
}

// ── addons ───────────────────────────────────────────────────────────────────

async function refreshAddons() {
  S.scan = await call<Scan>("addons_scan");
  if (S.tab === "addons") render();
}

function addonRow(title: string, sub: string, tag: string, tagClass: string, actions: [string, () => void, boolean][]): HTMLElement {
  return h("div", { class: "row" },
    h("div", { class: "info" },
      h("div", {}, h("span", { class: "name" }, title), tag ? h("span", { class: `tag ${tagClass}` }, tag) : null),
      sub ? h("div", { class: "sub", title: sub }, sub) : null),
    ...actions.map(([label, fn, accent]) => h("button", { class: `small${accent ? " accent" : ""}`, onclick: fn, disabled: S.busy }, label)));
}

function addonsPanel(): HTMLElement {
  const bar = h("div", { class: "toolbar" },
    h("h2", {}, tr("tab_addons")),
    h("button", { onclick: addGit }, tr("add_git")),
    h("button", { onclick: addCurseForge }, tr("add_cf")),
    h("button", { onclick: () => checkUpdates() }, tr("check_updates")),
    h("button", { onclick: updateAll }, tr("update_all")),
    h("button", { onclick: openAddonsFolder }, tr("open_folder")));
  const list = h("div", { class: "addons box scroll" });
  const sc = S.scan;
  if (!sc) {
    list.append(h("div", { class: "msg" }, tr("loading")));
  } else {
    const kindLabel = (k: string) => ({ git: tr("src_git"), curseforge: tr("src_cf"), url: tr("src_url") } as Record<string, string>)[k] ?? k;
    const installed = new Map(sc.installed.map((a) => [a.folder, a]));
    const owned = new Set(Object.values(sc.sources).flatMap((s) => s.folders));
    list.append(h("div", { class: "section" }, tr("addons_installed")));
    if (!sc.exists) list.append(h("div", { class: "msg" }, tr("addons_dir_missing")));
    let shown = 0;
    for (const [key, s] of Object.entries(sc.sources).sort((a, b) => a[1].title.localeCompare(b[1].title))) {
      const present = s.folders.filter((f) => installed.has(f));
      if (!present.length) continue;
      shown++;
      const author = installed.get(present[0])?.author;
      const latest = S.remote[key];
      const up = latest !== undefined && latest !== s.ref;
      list.append(addonRow(s.title,
        [kindLabel(s.kind), s.label, present.join(", "), author].filter(Boolean).join(" · "),
        up ? tr("update_avail") : latest ? tr("up_to_date") : "", up ? "up" : "ok",
        [[up ? tr("btn_update") : tr("btn_reinstall"), () => install(s), up],
         [tr("btn_remove"), () => removeSource(key, s.title), false]]));
    }
    for (const a of sc.installed) {
      if (owned.has(a.folder)) continue;
      shown++;
      list.append(addonRow(a.title, [tr("src_manual"), a.folder, a.author].filter(Boolean).join(" · "), "", "",
        [[tr("btn_remove"), () => removeFolder(a.folder), false]]));
    }
    if (!shown && sc.exists) list.append(h("div", { class: "msg" }, tr("no_addons")));
    list.append(h("div", { class: "section" }, tr("addons_recommended")));
    for (const r of recommended()) {
      const key = sourceKey(r.kind, r.url);
      const s = sc.sources[key];
      if (s && s.folders.some((f) => installed.has(f))) continue;
      list.append(addonRow(r.title ?? r.url, r.desc, kindLabel(r.kind), "src", [[tr("btn_install"), () => install(r), true]]));
    }
  }
  return h("div", { style: "display:flex;flex-direction:column;flex:1;min-height:0" }, bar, list);
}

function setBusy(on: boolean) {
  S.busy = on;
  progress(on ? 0.05 : null);
  if (S.tab === "addons") render();
}

async function install(src: Src): Promise<boolean> {
  if (S.busy) return false;
  const name = src.title || src.url;
  setBusy(true);
  logT("installing", { name });
  let ok = false;
  try {
    const res = await call<{ folders: string[]; ref: string; title: string }>("addon_install", {
      src: { kind: src.kind, url: src.url, title: src.title ?? null, default_name: src.default_name ?? null },
    });
    S.remote[sourceKey(src.kind, src.url)] = res.ref;
    logT("installed_ok", { name: res.title || name, folders: res.folders.join(", ") }, "ok");
    ok = true;
  } catch (e) {
    logT("install_failed", { name, e: errText(e) }, "err");
  }
  S.busy = false;
  progress(null);
  await refreshAddons();
  return ok;
}

async function removeSource(key: string, title: string) {
  if (!(await ask(tr("confirm_remove", { name: title }), { title: "Nexus Launcher", kind: "warning" }))) return;
  try {
    await call("addon_remove_source", { key });
    delete S.remote[key];
    logT("removed", { name: title }, "ok");
  } catch (e) {
    log(errText(e), "err");
  }
  refreshAddons();
}

async function removeFolder(folder: string) {
  if (!(await ask(tr("confirm_remove", { name: folder }), { title: "Nexus Launcher", kind: "warning" }))) return;
  try {
    await call("addon_remove_folder", { folder });
    logT("removed", { name: folder }, "ok");
  } catch (e) {
    log(errText(e), "err");
  }
  refreshAddons();
}

async function checkUpdates(): Promise<SourceEntry[]> {
  if (S.busy || !S.scan) return [];
  const entries = Object.entries(S.scan.sources);
  if (!entries.length) return [];
  setBusy(true);
  logT("checking");
  let i = 0;
  for (const [key, s] of entries) {
    try {
      S.remote[key] = await call<string>("addon_latest", { src: { kind: s.kind, url: s.url, title: s.title, default_name: s.default_name ?? null } });
    } catch (e) {
      log(`${s.title}: ${errText(e)}`, "err");
    }
    progress(++i / entries.length);
  }
  const todo = entries.filter(([k, s]) => S.remote[k] !== undefined && S.remote[k] !== s.ref).map(([, s]) => s);
  setBusy(false);
  logT("check_done", { n: todo.length }, "ok");
  return todo;
}

async function updateAll() {
  const todo = await checkUpdates();
  for (const s of todo) await install(s);
}

async function openAddonsFolder() {
  try {
    await call("addons_open_dir");
  } catch (e) {
    log(errText(e), "err");
  }
}

function askUrl(title: string, hint: string, valid: (s: string) => boolean, error: string): Promise<string | null> {
  return new Promise((resolve) => {
    const input = h("input", { type: "text", style: "width:100%" }) as HTMLInputElement;
    const err = h("div", { style: "color:var(--err);font-size:12px;min-height:16px;margin-top:4px" });
    const close = (v: string | null) => { overlay.remove(); resolve(v); };
    const ok = () => { const v = input.value.trim(); if (!valid(v)) { err.textContent = error; return; } close(v); };
    input.addEventListener("keydown", (e) => { if (e.key === "Enter") ok(); if (e.key === "Escape") close(null); });
    const overlay = h("div", { class: "overlay" },
      h("div", { class: "dialog", style: "width:min(560px,94vw)" },
        h("h3", {}, title), h("div", { style: "white-space:pre-line;font-size:13px;margin-bottom:8px" }, hint),
        input, err,
        h("div", { class: "dlgbtns" }, h("button", { onclick: () => close(null) }, tr("cancel")), h("button", { class: "accent", onclick: ok }, tr("ok")))));
    document.body.append(overlay);
    input.focus();
  });
}

const GIT_HOSTS = ["github.com", "gitlab.com", "gitea.com", "codeberg.org"];
function gitInfo(url: string): { repoUrl: string; repo: string } | null {
  try {
    const u = new URL(url);
    const segs = u.pathname.split("/").filter(Boolean);
    const host = u.hostname.toLowerCase();
    if (u.protocol !== "https:" || segs.length < 2 || !GIT_HOSTS.some((g) => host === g || host.endsWith(`.${g}`))) return null;
    const repo = segs[1].replace(/\.git$/, "");
    return { repoUrl: `https://${host}/${segs[0]}/${repo}`, repo };
  } catch {
    return null;
  }
}
const CF_RE = /^https:\/\/(?:www\.)?curseforge\.com\/wildstar\/ws-addons\/([A-Za-z0-9_-]+)/;

async function addGit() {
  const u = await askUrl(tr("dlg_git_title"), tr("dlg_git_hint"), (s) => gitInfo(s) !== null, tr("bad_git_url"));
  if (!u) return;
  const g = gitInfo(u)!;
  install({ kind: "git", url: g.repoUrl, title: g.repo });
}

async function addCurseForge() {
  const u = await askUrl(tr("dlg_cf_title"), tr("dlg_cf_hint"), (s) => CF_RE.test(s), tr("bad_cf_url"));
  if (!u) return;
  install({ kind: "curseforge", url: `https://www.curseforge.com/wildstar/ws-addons/${u.match(CF_RE)![1]}`, title: null });
}

// ── account ──────────────────────────────────────────────────────────────────

function accountPanel(): HTMLElement {
  const box = S.creds.email
    ? h("div", { class: "who" },
        h("b", {}, tr("logged_in_as", { email: S.creds.email })),
        h("span", {}, `(${S.creds.saved ? tr("login_saved") : tr("login_session")})`),
        h("button", { class: "small", onclick: logout }, tr("acc_logout")))
    : loginBox();
  const items: [string, string, boolean][] = [
    [tr("acc_dashboard"), "/dashboard", true], [tr("acc_chars"), "/characters", true],
    [tr("acc_bugs"), "/dashboard#my-bug-reports", true], [tr("acc_settings"), "/settings", false],
    [tr("acc_register"), "/register", false]];
  return h("div", { class: "account box" },
    h("div", { class: "acc" },
      h("h1", {}, tr("account_title")),
      h("div", {}, tr("account_text")), h("div", {}, tr("account_text2")),
      box,
      h("div", { class: "grid" }, ...items.map(([label, path, main]) => h("button", { class: main ? "main" : "", onclick: () => portal(path) }, label))),
      h("div", { class: "hint" }, tr("acc_bug_hint"))));
}

function loginBox(): HTMLElement {
  const email = h("input", { type: "email", autocomplete: "username" }) as HTMLInputElement;
  const pw = h("input", { type: "password", autocomplete: "current-password" }) as HTMLInputElement;
  const remember = h("input", { type: "checkbox", checked: true }) as HTMLInputElement;
  const err = h("div", { class: "e" }, S.loginError);
  const go = async () => {
    if (!email.value.trim() || !pw.value) { err.textContent = tr("login_need"); return; }
    try {
      S.creds = await call("creds_set", { email: email.value.trim(), password: pw.value, remember: remember.checked });
    } catch (e) {
      // the system store failed: keep the session login only
      logT("creds_store_failed", { e: errText(e) }, "err");
      S.creds = await call("creds_set", { email: email.value.trim(), password: pw.value, remember: false });
    }
    S.loginError = "";
    render();
    logT("login_checking");
    try {
      await call("portal_verify");
    } catch (e) {
      log(errText(e), "err");
    }
  };
  [email, pw].forEach((i) => i.addEventListener("keydown", (e) => { if (e.key === "Enter") go(); }));
  return h("div", { class: "loginbox" },
    h("div", { class: "h" }, tr("login_title")),
    h("label", {}, tr("email")), email, h("button", { class: "accent go", onclick: go }, tr("login_btn")),
    h("label", {}, tr("password")), pw,
    h("label", { class: "opt" }, remember, " ", S.info?.os === "windows" ? tr("remember") : tr("remember_store")),
    err);
}

async function logout() {
  await call("creds_clear");
  S.creds = { email: null, saved: false };
  logT("logged_out", {}, "ok");
  render();
}

async function portal(path: string) {
  try {
    await call("portal_open", { path });
  } catch (e) {
    log(errText(e), "err");
    openLink((S.info?.server ?? "") + path);
  }
}

// ── play ─────────────────────────────────────────────────────────────────────

async function pickExe(initial = ""): Promise<string | null> {
  const f = await pickDialog({ title: "WildStar64.exe", defaultPath: initial || undefined, filters: [{ name: "WildStar64.exe", extensions: ["exe"] }] });
  if (typeof f !== "string") return null;
  return f.replace(/[\\/][^\\/]+$/, "");
}

async function refreshInfo() {
  S.info = await call<Info>("app_info");
}

/** No client yet: choose WildStar64.exe of an existing install. */
async function pickExistingClient() {
  const dir = await pickExe();
  if (!dir) return false;
  if (await call<string | null>("game_check", { dir })) {
    await saveConfig({ game_dir: dir });
    await refreshInfo();
    logT("set_found", {}, "ok");
    render();
    return true;
  }
  logT("set_notfound", {}, "err");
  return false;
}

// ── client download (archive.org) ───────────────────────────────────────────

interface ClientInfo {
  page: string;
  base: { download: number; disk: number };
  langs: Record<string, { download: number; disk: number }>;
  default_dir: string;
}

interface ClientProgress { phase: "check" | "download"; file: string; done: number; total: number }

function gb(n: number): string {
  return `${(n / 1e9).toLocaleString(S.lang, { minimumFractionDigits: 1, maximumFractionDigits: 1 })} GB`;
}

function openClientDownload(dirInput?: HTMLInputElement) {
  const want = new Set(["en", S.config.client_lang || "", S.lang].filter((l) => ["en", "de", "fr"].includes(l)));
  // an existing install (repair, more languages) or the folder typed in the settings
  const dir = h("input", { type: "text", value: dirInput?.value.trim() || (S.info?.game_exe ? S.info.game_dir : "") }) as HTMLInputElement;
  const boxes = (["en", "de", "fr"] as const).map((l) =>
    [l, h("input", { type: "checkbox", checked: want.has(l) }) as HTMLInputElement] as const);
  const sizeNote = h("div", { class: "note dim" }, tr("dl_listing"));
  const runNote = h("div", { class: "note dim" }, tr("dl_resume"));
  const bar = h("div");
  let info: ClientInfo | null = null;
  let running = false;

  const langs = () => boxes.filter(([, b]) => b.checked).map(([l]) => l);
  const showSize = () => {
    if (!info) return;
    const dl = langs().reduce((n, l) => n + (info!.langs[l]?.download ?? 0), info.base.download);
    const disk = langs().reduce((n, l) => n + (info!.langs[l]?.disk ?? 0), info.base.disk);
    sizeNote.textContent = tr("dl_size", { dl: gb(dl), disk: gb(disk) });
    sizeNote.className = "note dim";
  };
  boxes.forEach(([, b]) => b.addEventListener("change", showSize));

  const startBtn = h("button", { class: "accent", onclick: () => start() }, tr("dl_start")) as HTMLButtonElement;
  const closeBtn = h("button", { onclick: () => close() }, tr("close")) as HTMLButtonElement;
  const close = () => {
    if (running) { call("client_cancel"); return; }
    unlisten.then((f) => f());
    overlay.remove();
  };
  // speed over the last ~10 s of samples (download phase only)
  const samples: [number, number][] = [];
  const speedText = (done: number): [string, string] => {
    const now = Date.now();
    samples.push([now, done]);
    while (samples.length > 2 && now - samples[0][0] > 10_000) samples.shift();
    const [t0, d0] = samples[0];
    const rate = now > t0 ? (done - d0) / ((now - t0) / 1000) : 0;
    if (rate <= 0 || now - t0 < 2000) return ["… MB/s", "…"];
    const left = Math.max(0, (curTotal - done) / rate);
    const h = Math.floor(left / 3600), m = Math.ceil((left % 3600) / 60);
    return [`${(rate / 1e6).toLocaleString(S.lang, { maximumFractionDigits: 1 })} MB/s`, h ? `${h} h ${m} min` : `${m} min`];
  };
  let curTotal = 0;
  const unlisten = listen<ClientProgress>("client-progress", ({ payload: p }) => {
    curTotal = p.total;
    if (p.phase === "check") samples.length = 0;
    const frac = p.total ? p.done / p.total : 0;
    bar.style.width = `${frac * 100}%`;
    progress(frac);
    const file = p.file.split("/").pop() || p.file;
    runNote.textContent = p.phase === "check"
      ? tr("dl_checking", { file })
      : (([speed, eta]) => tr("dl_running", { file, done: gb(p.done), total: gb(p.total), pct: Math.floor(frac * 100), speed, eta }))(speedText(p.done));
    runNote.className = "note";
  });

  async function start() {
    const l = langs();
    if (!l.length) { runNote.textContent = tr("dl_need_lang"); runNote.className = "note err"; return; }
    if (!dir.value.trim()) { dir.focus(); return; }
    running = true;
    startBtn.disabled = true;
    closeBtn.textContent = tr("cancel");
    try {
      const d = await call<string>("client_download", { dir: dir.value.trim(), langs: l });
      S.config = await call("get_config");
      if (!l.includes(S.config.client_lang || "en")) await saveConfig({ client_lang: l[0] });
      await refreshInfo();
      running = false;
      close();
      render();
      logT("dl_done", { dir: d }, "ok");
    } catch (e) {
      running = false;
      const cancelled = String(e) === "cancelled";
      runNote.textContent = cancelled ? tr("dl_cancelled") : tr("dl_failed", { e: errText(e) });
      runNote.className = `note ${cancelled ? "dim" : "err"}`;
      log(runNote.textContent, cancelled ? "" : "err");
    } finally {
      startBtn.disabled = false;
      closeBtn.textContent = tr("close");
      progress(null);
    }
  }

  const browse = async () => {
    const d = await pickDialog({ directory: true, defaultPath: dir.value || undefined });
    if (typeof d === "string") dir.value = d;
  };

  const overlay = h("div", { class: "overlay", style: "z-index:20" },
    h("div", { class: "dialog" },
      h("h3", {}, tr("dl_title")),
      h("div", { class: "form" },
        h("div", { class: "note dim", style: "grid-column:1/4;margin:0" }, tr("dl_source"), " ", link(tr("dl_item"), "https://archive.org/details/wildstar_client")),
        h("label", { class: "l" }, tr("dl_dir")), dir,
        h("button", { class: "small", onclick: browse }, tr("set_browse")),
        h("label", { class: "l" }, tr("dl_langs")),
        h("div", { class: "btns" }, ...boxes.map(([l, b]) => h("label", {}, b, " ", CLIENT_LANG_NAMES[l]))),
        h("span"),
        sizeNote,
        h("div", { class: "prog", style: "grid-column:2/4" }, bar),
        runNote),
      h("div", { class: "dlgbtns" },
        h("button", { class: "spacer", onclick: async () => { if (!running && await pickExistingClient()) close(); } }, tr("dl_have_client")),
        closeBtn, startBtn)));
  overlay.addEventListener("keydown", (e) => { if ((e as KeyboardEvent).key === "Escape") close(); });
  document.body.append(overlay);

  call<ClientInfo>("client_info").then((i) => {
    info = i;
    if (!dir.value.trim()) dir.value = i.default_dir;
    showSize();
  }).catch((e) => {
    sizeNote.textContent = tr("dl_list_failed", { e: errText(e) });
    sizeNote.className = "note err";
  });
}

async function play() {
  if (!S.info?.game_exe) {
    openClientDownload();
    return;
  }
  await refreshInfo(); // installed languages may have changed
  const missing = missingLang();
  if (missing) { langMissingStatus(missing, S.info!.client_langs); return; }
  logT("launching");
  try {
    await call("launch_game");
    logT("launched", {}, "ok");
    if (S.config.minimize_on_launch !== false) getCurrentWindow().minimize();
  } catch (e) {
    const msg = errText(e);
    if (String(e).startsWith("lang_missing:")) {
      const [, lang, have] = String(e).split(":");
      langMissingStatus(lang, have ? have.split(",") : []);
      return;
    }
    logT("launch_failed", { e: msg }, "err");
    if (String(e) === "linux_no_launcher") openLink(`${S.info!.server}/download`);
  }
}

// ── settings & log ───────────────────────────────────────────────────────────

function openSettings() {
  const info = S.info!;
  const c = S.config;
  const field = (v: string) => h("input", { type: "text", value: v }) as HTMLInputElement;
  const game = field(c.game_dir ?? info.game_dir ?? "");
  const gameNote = h("div", { class: "note" });
  const check = async () => {
    const ok = await call<string | null>("game_check", { dir: game.value });
    gameNote.textContent = ok ? tr("set_found") : tr("set_notfound");
    gameNote.className = `note ${ok ? "ok" : "err"}`;
  };
  game.addEventListener("input", check);
  check();
  const addons = field(c.addons_dir ?? info.default_addons_dir);
  const select = (opts: [string, string][], cur: string) =>
    h("select", {}, ...opts.map(([v, l]) => h("option", { value: v, selected: v === cur }, l))) as HTMLSelectElement;
  const have = info.client_langs ?? [];
  const clientLang = select(
    (["en", "de", "fr"] as const).map((l) => [l, have.length && !have.includes(l) ? `${CLIENT_LANG_NAMES[l]} (${tr("not_installed")})` : CLIENT_LANG_NAMES[l]] as [string, string]),
    c.client_lang ?? "en");
  if (have.length) Array.from(clientLang.options).forEach((o) => { o.disabled = !have.includes(o.value); });
  const uiLang = select([["de", "Deutsch"], ["en", "English"], ["fr", "Français"]], S.lang);
  const theme = select(THEMES.map(([k, l]) => [k, k === "nexus" ? `${l} (${tr("theme_default")})` : l] as [string, string]), c.theme ?? "nexus");
  theme.addEventListener("change", () => applyTheme(theme.value));
  const server = field(info.server);
  const minimize = h("input", { type: "checkbox", checked: c.minimize_on_launch !== false }) as HTMLInputElement;
  const macWine = field(c.mac_wine ?? ""), macPrefix = field(c.mac_prefix ?? ""), macArgs = field(c.mac_wine_args ?? ""), macScript = field(c.mac_script ?? "");

  const browse = async (input: HTMLInputElement) => {
    const d = await pickDialog({ directory: true, defaultPath: input.value || undefined });
    if (typeof d === "string") { input.value = d; input.dispatchEvent(new Event("input")); }
  };
  const browseFile = async (input: HTMLInputElement) => {
    const f = await pickDialog({ defaultPath: input.value || undefined });
    if (typeof f === "string") input.value = f;
  };

  const rows: Child[] = [
    h("label", { class: "l" }, tr("set_game")), game,
    h("div", { class: "btns" },
      h("button", { class: "small", onclick: () => browse(game) }, tr("set_browse")),
      h("button", { class: "small", onclick: async () => { const d = await pickExe(game.value); if (d) { game.value = d; check(); } } }, tr("pick_exe")),
      h("button", { class: "small", onclick: () => { close(); openClientDownload(game); } }, tr("set_download"))),
    gameNote,
    h("label", { class: "l" }, tr("set_addons")), addons,
    h("div", { class: "btns" },
      h("button", { class: "small", onclick: () => browse(addons) }, tr("set_browse")),
      h("button", { class: "small", onclick: () => { addons.value = info.default_addons_dir; } }, tr("set_default"))),
    h("label", { class: "l" }, tr("set_client_lang")), clientLang, h("span"),
    h("label", { class: "l" }, tr("set_ui_lang")), uiLang, h("span"),
    h("label", { class: "l" }, tr("set_theme")), theme, h("span"),
    h("label", { class: "l" }, tr("set_server")), server, h("span"),
    h("span"), h("label", {}, minimize, " ", tr("set_minimize")), h("span"),
  ];
  if (info.os === "linux") {
    rows.push(h("label", { class: "l" }, tr("set_linux")),
      h("div", { class: `note ${info.bezgelor_launcher ? "ok" : "err"}`, style: "grid-column:2;margin:0" },
        info.bezgelor_launcher ? tr("set_linux_found", { path: info.bezgelor_launcher }) : tr("set_linux_missing")),
      h("button", { class: "small", onclick: () => openLink(`${info.server}/download`) }, tr("set_linux_guide")));
  }
  if (info.os === "macos") {
    rows.push(h("div", { class: "sub" }, tr("mac_section")),
      h("div", { class: "note dim", style: "grid-column:1/4;margin:0" }, tr("mac_hint")),
      h("label", { class: "l" }, tr("set_mac_script")), macScript, h("button", { class: "small", onclick: () => browseFile(macScript) }, tr("set_browse")),
      h("label", { class: "l" }, tr("set_mac_wine")), macWine, h("button", { class: "small", onclick: () => browseFile(macWine) }, tr("set_browse")),
      h("label", { class: "l" }, tr("set_mac_prefix")), macPrefix, h("button", { class: "small", onclick: () => browse(macPrefix) }, tr("set_browse")),
      h("label", { class: "l" }, tr("set_mac_args")), macArgs, h("span"));
  }

  const close = () => { applyTheme(S.config.theme); overlay.remove(); };
  const save = async () => {
    const srv = server.value.trim().replace(/\/+$/, "");
    // debug builds also take a local development server over plain HTTP
    const localDev = info.dev && /^http:\/\/(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/i.test(srv);
    const patch: Record<string, unknown> = {
      game_dir: game.value.trim() || null,
      addons_dir: addons.value.trim() && addons.value.trim() !== info.default_addons_dir ? addons.value.trim() : null,
      client_lang: clientLang.value,
      ui_lang: uiLang.value,
      server: srv.startsWith("https://") || localDev ? srv : null,
      minimize_on_launch: minimize.checked,
      theme: theme.value === "nexus" ? null : theme.value,
    };
    if (info.os === "macos") Object.assign(patch, {
      mac_wine: macWine.value.trim() || null, mac_prefix: macPrefix.value.trim() || null,
      mac_wine_args: macArgs.value.trim() || null, mac_script: macScript.value.trim() || null });
    const serverChanged = (patch.server ?? "https://bezgelor.com") !== info.server;
    await saveConfig(patch);
    S.lang = uiLang.value;
    await refreshInfo();
    close();
    gameStatus();
    render();
    if (serverChanged) { loadStatus(); loadNews(); S.notes = null; }
    if (S.tab === "addons") refreshAddons();
  };

  const overlay = h("div", { class: "overlay" },
    h("div", { class: "dialog" },
      h("h3", {}, tr("settings")),
      h("div", { class: "form" }, ...rows),
      h("div", { class: "about" },
        h("b", {}, tr("set_about")), "\n",
        tr("about_text", { app: "Nexus Launcher", ver: info.version, author: ORIGINAL.author, project: ORIGINAL.project }), "\n",
        `${tr("data_dir")}: ${info.data_dir ?? ""}${info.portable ? ` (${tr("portable")})` : ""}`, "\n",
        tr("support_author"), " ", link("Ko-fi", ORIGINAL.kofi), " · ", link("Buy Me a Coffee", ORIGINAL.bmac)),
      h("div", { class: "dlgbtns" },
        h("button", { class: "spacer", onclick: showLog }, tr("set_logs")),
        h("button", { onclick: close }, tr("cancel")),
        h("button", { class: "accent", onclick: save }, tr("save")))));
  overlay.addEventListener("keydown", (e) => { if ((e as KeyboardEvent).key === "Escape") close(); });
  document.body.append(overlay);
}

function showLog() {
  const close = () => overlay.remove();
  const pre = h("pre", { class: "log" }, S.log.join("\n"));
  const overlay = h("div", { class: "overlay", style: "z-index:20" },
    h("div", { class: "dialog" }, h("h3", {}, tr("logs")), pre,
      h("div", { class: "dlgbtns" }, h("button", { onclick: close }, tr("close")))));
  overlay.tabIndex = -1;
  overlay.addEventListener("keydown", (e) => { if ((e as KeyboardEvent).key === "Escape") close(); });
  document.body.append(overlay);
  overlay.focus();
  pre.scrollTop = pre.scrollHeight;
}

// ── themes ───────────────────────────────────────────────────────────────────

const THEMES: [string, string][] = [
  ["nexus", "Nexus"],
  ["blighthaven", "Blighthaven"],
  ["whitevale", "Whitevale"],
  ["crimson", "Crimson Isle"],
  ["everstar", "Everstar Grove"],
];

function applyTheme(t: string | undefined) {
  const id = THEMES.some(([k]) => k === t) ? t! : "nexus";
  if (id === "nexus") document.documentElement.removeAttribute("data-theme");
  else document.documentElement.setAttribute("data-theme", id);
}

// ── start ────────────────────────────────────────────────────────────────────

function guessLang(): string {
  const l = (navigator.language || "en").slice(0, 2).toLowerCase();
  return ["de", "fr"].includes(l) ? l : "en";
}

async function start() {
  S.config = await call("get_config");
  applyTheme(S.config.theme);
  S.lang = S.config.ui_lang || guessLang();
  await refreshInfo();
  S.creds = await call("creds_status");
  render();
  S.log.push(`Nexus Launcher ${S.info!.version} — ${S.info!.server}`);
  gameStatus();
  listen<{ status: string; message: string }>("portal-status", ({ payload }) => {
    const email = S.creds.email ?? "";
    if (payload.status === "ok") logT("login_ok", { email }, "ok");
    else if (payload.status === "totp") logT("login_totp");
    else {
      logT("login_fail", { msg: payload.message || "?" }, "err");
      // wrong credentials: forget them and show the sign-in form again
      S.loginError = payload.message || "?";
      call("creds_clear").then(() => { S.creds = { email: null, saved: false }; render(); });
    }
  });
  loadStatus();
  loadNews();
  setInterval(loadStatus, 60_000);
  // links inside the page never navigate the launcher window
  document.addEventListener("click", (e) => {
    const a = (e.target as Element).closest?.("a");
    if (a && !a.getAttribute("href")?.startsWith("#") && a.getAttribute("href")) e.preventDefault();
  });
}

start();

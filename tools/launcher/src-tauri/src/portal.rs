//! The account portal: the server's own pages in a second window of the app.
//!
//! When the site shows its sign-in page and credentials are known, a script fills
//! in the LiveView form and submits it once the view has joined (before that,
//! LiveView would not handle the submit and the browser would send the form as a
//! GET with the password in the URL — the script blocks any native submit). The
//! script reports a failed sign-in through the `portal_report` command, which is
//! the only command the portal window may call (runtime capability, server URL only).

use crate::creds::Creds;
use serde_json::json;
use std::sync::Mutex;
use tauri::{AppHandle, Emitter, Manager, WebviewUrl, WebviewWindow, WebviewWindowBuilder};

pub const LABEL: &str = "portal";

#[derive(Default)]
pub struct PortalState {
    pub target: Option<url::Url>,
    pub creds: Option<Creds>,
    pub tried: bool,
    pub done: bool,
    pub capability_for: Option<String>,
    /// Hidden window that only checks the sign-in, closed afterwards
    /// (shown when the site asks for a two-factor code).
    pub verify: bool,
}

const LOGIN_JS: &str = r#"
(function(email, pw){
  if (window.__nxLogin) { return; }
  window.__nxLogin = 'wait';
  var started = Date.now();
  function report(status, message){
    try {
      var t = window.__TAURI_INTERNALS__;
      if (t && t.invoke) { t.invoke('portal_report', {status: status, message: message || ''}); }
    } catch (e) {}
  }
  function joined(){
    var main = document.querySelector('[data-phx-main]');
    return !!(main && main.classList.contains('phx-connected'));
  }
  function guard(f){
    if (f.__nxGuard) return;
    f.__nxGuard = true;
    window.addEventListener('submit', function(e){ if (e.target === f) { e.preventDefault(); } });
  }
  function go(){
    var f = document.querySelector('form[phx-submit="login"]');
    if (f) guard(f);
    if (!f || !joined()) {
      if (Date.now() - started > 20000) { window.__nxLogin = 'error'; report('fail', 'page did not connect'); return; }
      return setTimeout(go, 150);
    }
    var em = f.querySelector('input[name="login[email]"]');
    var pw_ = f.querySelector('input[name="login[password]"]');
    if (!em || !pw_) { window.__nxLogin = 'error'; report('fail', 'form not found'); return; }
    em.value = email; pw_.value = pw;
    em.dispatchEvent(new Event('input', {bubbles: true}));
    pw_.dispatchEvent(new Event('input', {bubbles: true}));
    window.__nxLogin = 'sent';
    var btn = f.querySelector('button[type="submit"], button:not([type])');
    if (f.requestSubmit) { f.requestSubmit(btn || undefined); } else if (btn) { btn.click(); }
    var n = 0;
    (function watch(){
      var e = document.getElementById('login-error');
      if (e) { window.__nxLogin = 'error'; report('fail', e.innerText.trim()); return; }
      if (location.pathname.indexOf('/auth/totp-verify') === 0) { report('totp', ''); return; }
      if (++n < 200) setTimeout(watch, 100);
    })();
  }
  go();
})(%EMAIL%, %PASSWORD%);
"#;

fn login_script(c: &Creds) -> String {
    LOGIN_JS
        .replace(
            "%EMAIL%",
            &serde_json::to_string(&c.email).unwrap_or_default(),
        )
        .replace(
            "%PASSWORD%",
            &serde_json::to_string(&c.password).unwrap_or_default(),
        )
}

fn status(app: &AppHandle, status: &str, message: &str) {
    let _ = app.emit_to(
        "main",
        "portal-status",
        json!({ "status": status, "message": message }),
    );
}

/// After the result of a hidden sign-in check: show the window for a two-factor
/// code, otherwise close it. Runs on a task, not inside the window's own callback.
fn finish_verify(app: &AppHandle, st: &mut PortalState, status_: &str) {
    if !st.verify {
        return;
    }
    st.verify = false;
    if let Some(w) = app.get_webview_window(LABEL) {
        let show = status_ == "totp";
        tauri::async_runtime::spawn(async move {
            if show {
                let _ = w.show();
                let _ = w.set_focus();
            } else {
                let _ = w.destroy();
            }
        });
    }
}

/// Called after every finished page load in the portal window.
fn on_loaded(window: &WebviewWindow, loaded: &url::Url) {
    let app = window.app_handle().clone();
    let state = app.state::<Mutex<PortalState>>();
    let mut st = state.lock().unwrap_or_else(|e| e.into_inner());
    let path = loaded.path().to_string();
    if st.done {
        return;
    }
    if path.starts_with("/login")
        && loaded
            .query()
            .map(|q| q.contains("password"))
            .unwrap_or(false)
    {
        st.done = true;
        status(&app, "fail", "form was sent without LiveView");
        finish_verify(&app, &mut st, "fail");
        return;
    }
    if path.starts_with("/login") {
        if let (Some(c), false) = (st.creds.clone(), st.tried) {
            st.tried = true;
            let _ = window.eval(login_script(&c));
        }
        return;
    }
    if path.starts_with("/auth/totp-verify") {
        st.done = true;
        status(&app, "totp", "");
        finish_verify(&app, &mut st, "totp");
        return;
    }
    if path.starts_with("/auth") {
        return;
    }
    // A signed-in page.
    if st.creds.is_some() {
        st.done = true;
        status(&app, "ok", "");
        if st.verify {
            finish_verify(&app, &mut st, "ok");
            return;
        }
        if st.tried {
            if let Some(t) = st.target.clone() {
                if t.path() != path || t.fragment().is_some() {
                    let _ = window.navigate(t);
                }
            }
        }
    }
}

pub fn open(
    app: &AppHandle,
    url: url::Url,
    creds: Option<Creds>,
    server: &str,
    visible: bool,
) -> Result<(), String> {
    if !visible {
        // a check always starts in a fresh hidden window
        if let Some(w) = app.get_webview_window(LABEL) {
            let _ = w.destroy();
        }
    }
    {
        let state = app.state::<Mutex<PortalState>>();
        let mut st = state.lock().unwrap_or_else(|e| e.into_inner());
        st.target = Some(url.clone());
        st.creds = creds;
        st.tried = false;
        st.done = false;
        st.verify = !visible;
        // The portal may call `portal_report`, and only from the server's own pages.
        if st.capability_for.as_deref() != Some(server) {
            let id: String = server
                .chars()
                .map(|c| if c.is_ascii_alphanumeric() { c } else { '-' })
                .collect();
            let cap = tauri::ipc::CapabilityBuilder::new(format!("portal-{id}"))
                .remote(format!("{server}/*"))
                .window(LABEL)
                .permission("allow-portal-report");
            if app.add_capability(cap).is_ok() {
                st.capability_for = Some(server.to_string());
            }
        }
    }
    if let Some(w) = app.get_webview_window(LABEL) {
        let _ = w.eval("window.__nxLogin = undefined;");
        w.navigate(url).map_err(|e| e.to_string())?;
        let _ = w.show();
        let _ = w.unminimize();
        let _ = w.set_focus();
        return Ok(());
    }
    let mut builder = WebviewWindowBuilder::new(app, LABEL, WebviewUrl::External(url))
        .title("Nexus Launcher — Portal")
        .inner_size(1180.0, 820.0)
        .min_inner_size(800.0, 560.0)
        .visible(visible)
        .on_page_load(|window, payload| {
            if payload.event() == tauri::webview::PageLoadEvent::Finished {
                on_loaded(&window, payload.url());
            }
        });
    builder = builder.data_directory(crate::data_dir(app).join("webview"));
    builder.build().map(|_| ()).map_err(|e| e.to_string())
}

pub fn report(app: &AppHandle, status_: &str, message: &str) {
    let state = app.state::<Mutex<PortalState>>();
    let mut st = state.lock().unwrap_or_else(|e| e.into_inner());
    if st.done {
        return;
    }
    let s = match status_ {
        "totp" => "totp",
        _ => "fail",
    };
    st.done = true;
    let msg: String = message.chars().take(300).collect();
    status(app, s, &msg);
    finish_verify(app, &mut st, s);
}

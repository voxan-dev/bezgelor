//! Website credentials: kept in memory for the session, optionally saved in the
//! system credential store (Windows Credential Manager, macOS Keychain, Secret
//! Service on Linux) through the `keyring` crate. The config file only records
//! the e-mail address of a saved login, never the password.

use crate::config::Config;
use serde_json::{json, Value};

const SERVICE: &str = "NexusLauncher";

#[derive(Clone)]
pub struct Creds {
    pub email: String,
    pub password: String,
}

fn saved_email(cfg: &Config) -> Option<String> {
    cfg.load()
        .get("portal_login")
        .and_then(|v| v["email"].as_str())
        .map(String::from)
}

pub fn load_saved(cfg: &Config) -> Option<Creds> {
    let email = saved_email(cfg)?;
    let pw = keyring::Entry::new(SERVICE, &email)
        .ok()?
        .get_password()
        .ok()?;
    Some(Creds {
        email,
        password: pw,
    })
}

pub fn save(cfg: &Config, c: &Creds) -> Result<(), String> {
    keyring::Entry::new(SERVICE, &c.email)
        .and_then(|e| e.set_password(&c.password))
        .map_err(|e| format!("credential store: {e}"))?;
    let email = c.email.clone();
    cfg.update(|m| {
        m.insert("portal_login".into(), json!({ "email": email }));
    });
    Ok(())
}

pub fn clear_saved(cfg: &Config) {
    if let Some(email) = saved_email(cfg) {
        if let Ok(e) = keyring::Entry::new(SERVICE, &email) {
            let _ = e.delete_credential();
        }
    }
    cfg.update(|m| {
        m.remove("portal_login");
    });
}

pub fn status(cfg: &Config, session: &Option<Creds>) -> Value {
    let saved = saved_email(cfg);
    let email = session.as_ref().map(|c| c.email.clone()).or(saved.clone());
    json!({ "email": email, "saved": saved.is_some() })
}

//! Test builds made in the private "<user>/strata-builds" repo (see compilar_na_nuvem.bat).
//! Those builds know their repo (for the "Report a bug" button) and can ask for a tester code,
//! so a test build that leaks does not run for strangers. Public builds have none of this:
//! every value below comes from the build machine and is empty there.
//!
//! A tester code is `STRATA-<NAME>-<8 letters>`, where the letters are an HMAC of the name with
//! the secret key of the builds repo. New codes need no new build; a code is withdrawn by putting
//! its name in STRATA_TESTER_REVOKED and building again. Works offline, no server.
//! This keeps the build among friends; it is not copy protection (Strata is open source).

use hmac::{Hmac, Mac};
use sha2::Sha256;

fn set(v: Option<&'static str>) -> Option<&'static str> {
    v.map(str::trim).filter(|s| !s.is_empty())
}

/// "owner/strata-builds" in test builds, None in public builds.
pub fn repo() -> Option<&'static str> {
    set(option_env!("STRATA_BUILDS_REPO"))
}

/// GitHub run number of this test build ("12" → release build-12).
pub fn build_number() -> Option<&'static str> {
    set(option_env!("STRATA_BUILD_NUMBER"))
}

/// "owner/repo" whose releases (engine-…) hold Strata Engine, our KytyPS5 fork. Set by the cloud
/// build of both the public and the test builds: then Kyty's slot runs Strata Engine.
pub fn engine_repo() -> Option<&'static str> {
    set(option_env!("STRATA_ENGINE_REPO"))
}

fn key() -> Option<&'static str> {
    set(option_env!("STRATA_TESTER_KEY"))
}

fn revoked() -> &'static str {
    option_env!("STRATA_TESTER_REVOKED").unwrap_or("")
}

/// True when this build only opens with a tester code.
pub fn required() -> bool {
    key().is_some()
}

/// True when `code` opens this build (always true when no code is required).
pub fn unlocked(code: &str) -> bool {
    match key() {
        None => true,
        Some(k) => valid_with(k, revoked(), code),
    }
}

/// Name of the tester the code belongs to ("JOAO"), for the log and the bug report.
pub fn tester_name(code: &str) -> Option<String> {
    split(code).map(|(n, _)| n)
}

const B32: &[u8; 32] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";

/// The 8 letters for a name. tools/testers.ps1 computes exactly the same.
pub fn sign(key: &str, name: &str) -> String {
    let mut mac = <Hmac<Sha256> as Mac>::new_from_slice(key.as_bytes()).expect("any key length works");
    mac.update(format!("strata-tester:{name}").as_bytes());
    let d = mac.finalize().into_bytes();
    let n = d[..5].iter().fold(0u64, |a, b| (a << 8) | *b as u64);
    (0..8).rev().map(|i| B32[((n >> (i * 5)) & 31) as usize] as char).collect()
}

/// "strata-joao-7f3k9q2m" → ("JOAO", "7F3K9Q2M")
fn split(code: &str) -> Option<(String, String)> {
    let c: String = code.trim().to_uppercase().chars().filter(|c| !c.is_whitespace()).collect();
    let c = c.strip_prefix("STRATA-").unwrap_or(&c);
    let (name, sig) = c.rsplit_once('-')?;
    let ok = !name.is_empty() && name.len() <= 24 && name.chars().all(|c| c.is_ascii_alphanumeric()) && sig.len() == 8;
    ok.then(|| (name.to_string(), sig.to_string()))
}

pub fn valid_with(key: &str, revoked: &str, code: &str) -> bool {
    let Some((name, sig)) = split(code) else { return false };
    if revoked.split([',', ';', ' ', '\n']).any(|r| r.trim().eq_ignore_ascii_case(&name)) {
        return false;
    }
    // Letters people mix up are read the forgiving way (O→0, I/L→1).
    let fix = |s: &str| s.replace('O', "0").replace(['I', 'L'], "1");
    fix(&sig) == sign(key, &name)
}

#[cfg(test)]
mod tests {
    use super::*;

    // Same values as the self-check in tools/testers.ps1.
    #[test]
    fn known_code() {
        assert_eq!(sign("test-key", "JOAO"), KNOWN);
    }
    const KNOWN: &str = "A8FHQJRR";

    #[test]
    fn codes() {
        let s = sign("k1", "MANO");
        assert!(valid_with("k1", "", &format!("STRATA-MANO-{s}")));
        assert!(valid_with("k1", "", &format!("  strata-mano-{}  ", s.to_lowercase())));
        assert!(valid_with("k1", "", &format!("MANO-{s}")));
        assert!(!valid_with("k2", "", &format!("STRATA-MANO-{s}")));
        assert!(!valid_with("k1", "", &format!("STRATA-OUTRO-{s}")));
        assert!(!valid_with("k1", "PEDRO, mano", &format!("STRATA-MANO-{s}")));
        assert!(!valid_with("k1", "", ""));
        assert!(!valid_with("k1", "", "STRATA-MANO"));
    }
}

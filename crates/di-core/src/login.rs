//! Launch-at-login planning.
//!
//! This encodes the fix for the AutoRaise login bug: registration is treated as
//! desired state, not as a one-shot checkbox. Every launch compares what the
//! user wants with what the OS actually has registered, and repairs it:
//!
//! * app moved / re-installed → the stale registration is replaced;
//! * macOS wants approval → deep-link straight into Login Items;
//! * registration vanished → register again;
//! * user turned it off → unregister.
//!
//! The shell performs the resulting side effect (SMAppService on macOS, the
//! `Run` registry value on Windows).

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LoginStatus {
    Enabled,
    Disabled,
    RequiresApproval,
    NotFound,
    Unsupported,
}

impl LoginStatus {
    /// Stable numeric code used across the FFI boundary.
    pub fn code(self) -> u32 {
        match self {
            LoginStatus::Enabled => 0,
            LoginStatus::Disabled => 1,
            LoginStatus::RequiresApproval => 2,
            LoginStatus::NotFound => 3,
            LoginStatus::Unsupported => 4,
        }
    }

    pub fn from_code(code: u32) -> Self {
        match code {
            0 => LoginStatus::Enabled,
            1 => LoginStatus::Disabled,
            2 => LoginStatus::RequiresApproval,
            3 => LoginStatus::NotFound,
            _ => LoginStatus::Unsupported,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LoginAction {
    None,
    Register,
    Unregister,
    OpenSystemSettings,
    /// Remove the old registration first, then register the current path.
    ReRegister,
}

impl LoginAction {
    pub fn code(self) -> u32 {
        match self {
            LoginAction::None => 0,
            LoginAction::Register => 1,
            LoginAction::Unregister => 2,
            LoginAction::OpenSystemSettings => 3,
            LoginAction::ReRegister => 4,
        }
    }
}

/// Decide what to do.
///
/// `registered_path_matches` is `true` when the OS registration points at the
/// currently running app bundle/executable. A `false` value is what makes the
/// old "it is enabled but never starts" state self-heal.
pub fn plan(desired: bool, status: LoginStatus, registered_path_matches: bool) -> LoginAction {
    if status == LoginStatus::Unsupported {
        return LoginAction::None;
    }

    if desired {
        match status {
            LoginStatus::RequiresApproval => LoginAction::OpenSystemSettings,
            LoginStatus::Enabled if registered_path_matches => LoginAction::None,
            LoginStatus::Enabled => LoginAction::ReRegister,
            LoginStatus::Disabled | LoginStatus::NotFound => LoginAction::Register,
            LoginStatus::Unsupported => LoginAction::None,
        }
    } else if status == LoginStatus::NotFound {
        LoginAction::None
    } else {
        LoginAction::Unregister
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn healthy_state_is_a_no_op() {
        assert_eq!(plan(true, LoginStatus::Enabled, true), LoginAction::None);
    }

    #[test]
    fn stale_registration_is_replaced() {
        assert_eq!(
            plan(true, LoginStatus::Enabled, false),
            LoginAction::ReRegister
        );
    }

    #[test]
    fn missing_registration_is_recreated() {
        assert_eq!(
            plan(true, LoginStatus::NotFound, false),
            LoginAction::Register
        );
        assert_eq!(
            plan(true, LoginStatus::Disabled, false),
            LoginAction::Register
        );
    }

    #[test]
    fn approval_opens_login_items() {
        assert_eq!(
            plan(true, LoginStatus::RequiresApproval, true),
            LoginAction::OpenSystemSettings
        );
    }

    #[test]
    fn turning_off_unregisters() {
        assert_eq!(
            plan(false, LoginStatus::Enabled, true),
            LoginAction::Unregister
        );
        assert_eq!(
            plan(false, LoginStatus::RequiresApproval, true),
            LoginAction::Unregister
        );
        assert_eq!(plan(false, LoginStatus::NotFound, false), LoginAction::None);
    }

    #[test]
    fn unsupported_platform_does_nothing() {
        assert_eq!(
            plan(true, LoginStatus::Unsupported, false),
            LoginAction::None
        );
        assert_eq!(
            plan(false, LoginStatus::Unsupported, false),
            LoginAction::None
        );
    }

    #[test]
    fn codes_roundtrip() {
        for status in [
            LoginStatus::Enabled,
            LoginStatus::Disabled,
            LoginStatus::RequiresApproval,
            LoginStatus::NotFound,
            LoginStatus::Unsupported,
        ] {
            assert_eq!(LoginStatus::from_code(status.code()), status);
        }
    }
}

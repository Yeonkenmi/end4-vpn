//! Reads a VPN config and decides whether it is safe to hand to NetworkManager.

pub mod configs;
pub mod network_manager;
mod openvpn;
pub mod profiles;
mod wireguard;

pub const MAX_SIZE: usize = 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    OpenVpn,
    WireGuard,
}

#[derive(Debug, PartialEq, Eq)]
pub struct Report {
    pub kind: Kind,
    /// The server asks for a username and password.
    pub needs_login: bool,
    /// OpenVPN options that point to a separate file instead of an inline block.
    pub external_files: Vec<&'static str>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Problem {
    Empty,
    TooLarge,
    NotText,
    Unrecognized,
    /// The option would run a program or load code.
    Blocked(&'static str),
    Missing(&'static str),
    Invalid(&'static str),
    /// Valid, but NetworkManager would behave differently from what the config asks for.
    Unsupported(&'static str),
    UnclosedBlock,
    UnclosedQuote,
    BadName,
    BadLogin,
    /// The option points to a file that is not part of the config.
    NeedsFile(&'static str),
    NoNetworkManager,
    NoOpenVpnPlugin,
    NoSuchProfile,
    SaveFailed,
    StillOn,
    RemoveFailed,
    Offline,
    LoginFailed,
    Unreachable,
    ConnectFailed,
    DisconnectFailed,
}

pub fn inspect(input: &[u8]) -> Result<Report, Problem> {
    if input.len() > MAX_SIZE {
        return Err(Problem::TooLarge);
    }
    let text = std::str::from_utf8(input).map_err(|_| Problem::NotText)?;
    if text.contains('\0') {
        return Err(Problem::NotText);
    }
    let text = text.strip_prefix('\u{feff}').unwrap_or(text);
    if text.trim().is_empty() {
        return Err(Problem::Empty);
    }
    if wireguard::looks_like(text) {
        wireguard::inspect(text)
    } else {
        openvpn::inspect(text)
    }
}

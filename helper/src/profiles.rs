//! Lists, connects, and disconnects the profiles NetworkManager already has.

use std::fs;

use crate::Problem;
use crate::network_manager::{is_uuid, nmcli, output};

/// Longer than a slow server needs, short enough to not look stuck.
const CONNECT_SECONDS: &str = "30";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum State {
    Off,
    Connecting,
    On,
}

#[derive(Debug, PartialEq, Eq)]
pub struct Profile {
    pub uuid: String,
    pub name: String,
    pub kind: &'static str,
    pub state: State,
    pub address: String,
    pub split_only: bool,
    /// Unix time, 0 if it was never connected.
    pub last_used: u64,
}

pub fn list() -> Result<Vec<Profile>, Problem> {
    let table = output(&[
        "-t",
        "-f",
        "UUID,TYPE,TIMESTAMP,STATE,FILENAME,NAME",
        "connection",
        "show",
    ])
    .ok_or(Problem::NoNetworkManager)?;
    let mut profiles: Vec<Profile> = table.lines().filter_map(parse_row).collect();
    if profiles.is_empty() {
        return Ok(profiles);
    }

    let mut args = vec!["-t", "-f"];
    args.push("connection.uuid,vpn.service-type,ipv4.never-default,IP4");
    args.extend(["connection", "show"]);
    for profile in &profiles {
        args.extend(["uuid", &profile.uuid]);
    }
    // Fails if a profile was deleted a moment ago, but still describes the others.
    let details = nmcli(&args)
        .output()
        .map_err(|_| Problem::NoNetworkManager)?
        .stdout;
    let details = String::from_utf8_lossy(&details).into_owned();
    add_details(&mut profiles, &details);
    // Other VPN plugins are not ours to manage.
    profiles.retain(|profile| !profile.kind.is_empty());
    Ok(profiles)
}

/// Connects one profile, after turning off any other.
pub fn connect(uuid: &str) -> Result<(), Problem> {
    check(uuid)?;
    for profile in list()?.iter().filter(|profile| profile.state != State::Off) {
        disconnect(&profile.uuid)?;
    }
    let result = nmcli(&["-w", CONNECT_SECONDS, "connection", "up", "uuid", uuid])
        .output()
        .map_err(|_| Problem::NoNetworkManager)?;
    if result.status.success() {
        return Ok(());
    }
    // After a timeout NetworkManager would otherwise keep trying in the background.
    let _ = output(&["connection", "down", "uuid", uuid]);
    Err(connect_problem(&String::from_utf8_lossy(&result.stderr)))
}

pub fn disconnect(uuid: &str) -> Result<(), Problem> {
    check(uuid)?;
    if output(&["connection", "down", "uuid", uuid]).is_some() {
        return Ok(());
    }
    let still_on = list()?
        .iter()
        .any(|p| p.uuid == uuid && p.state != State::Off);
    if still_on {
        Err(Problem::DisconnectFailed)
    } else {
        Ok(())
    }
}

/// Chooses between all traffic and only the VPN's own network, from the next connection on.
pub fn set_route(uuid: &str, all_traffic: bool) -> Result<(), Problem> {
    check(uuid)?;
    let own = if all_traffic { "no" } else { "yes" };
    let settings = ["ipv4.never-default", own, "ipv6.never-default", own];
    output(&[&["connection", "modify", "uuid", uuid], settings.as_slice()].concat())
        .map(|_| ())
        .ok_or(Problem::SaveFailed)
}

/// Whether openvpn runs on its own, for example from a terminal.
pub fn manual_openvpn() -> bool {
    let Ok(processes) = fs::read_dir("/proc") else {
        return false;
    };
    let name = |pid: &str| fs::read_to_string(format!("/proc/{pid}/comm")).unwrap_or_default();
    processes.flatten().any(|entry| {
        let pid = entry.file_name().to_string_lossy().into_owned();
        if !pid.bytes().all(|b| b.is_ascii_digit()) || name(&pid).trim() != "openvpn" {
            return false;
        }
        let status = fs::read_to_string(format!("/proc/{pid}/status")).unwrap_or_default();
        let parent = status
            .lines()
            .find_map(|line| line.strip_prefix("PPid:"))
            .unwrap_or("");
        // NetworkManager starts openvpn through nm-openvpn-service, cut to 15 letters by Linux.
        !name(parent.trim()).starts_with("nm-openvpn")
    })
}

fn check(uuid: &str) -> Result<(), Problem> {
    if is_uuid(uuid) {
        Ok(())
    } else {
        Err(Problem::NoSuchProfile)
    }
}

fn parse_row(line: &str) -> Option<Profile> {
    let mut columns = split_terse(line).into_iter();
    let uuid = columns.next().filter(|uuid| is_uuid(uuid))?;
    let kind = match columns.next()?.as_str() {
        "wireguard" => "WireGuard",
        "vpn" => "", // known once the plugin name is read
        _ => return None,
    };
    let last_used = columns.next()?.parse().unwrap_or(0);
    let state = match columns.next()?.as_str() {
        "activated" => State::On,
        "activating" => State::Connecting,
        _ => State::Off,
    };
    // Tunnels made by other programs, such as wg-quick, only exist in /run.
    if columns.next()?.starts_with("/run/") {
        return None;
    }
    let name = columns.next()?;
    Some(Profile {
        uuid,
        name,
        kind,
        state,
        address: String::new(),
        split_only: false,
        last_used,
    })
}

/// Splits `nmcli -t` output, where `\` escapes `:` and itself.
fn split_terse(line: &str) -> Vec<String> {
    let mut columns = vec![String::new()];
    let mut chars = line.chars();
    while let Some(c) = chars.next() {
        match c {
            ':' => columns.push(String::new()),
            '\\' => columns.last_mut().unwrap().extend(chars.next()),
            _ => columns.last_mut().unwrap().push(c),
        }
    }
    columns
}

fn add_details(profiles: &mut [Profile], details: &str) {
    let mut current = None;
    for (name, value) in details.lines().filter_map(|line| line.split_once(':')) {
        if name == "connection.uuid" {
            current = profiles.iter().position(|profile| profile.uuid == value);
        }
        let Some(profile) = current.map(|index| &mut profiles[index]) else {
            continue;
        };
        match name {
            "vpn.service-type" if value.ends_with(".openvpn") => profile.kind = "OpenVPN",
            "ipv4.never-default" => profile.split_only = value == "yes",
            "IP4.ADDRESS[1]" => {
                profile.address = value.split('/').next().unwrap_or("").to_owned();
            }
            _ => {}
        }
    }
}

fn connect_problem(message: &str) -> Problem {
    let message = message.to_lowercase();
    let has = |part: &str| message.contains(part);
    if has("secrets") || has("login failed") {
        Problem::LoginFailed
    } else if has("source connection") || has("base network") {
        Problem::Offline
    } else if has("timed out") || has("timeout expired") || has("in time") {
        Problem::Unreachable
    } else if has("unknown connection") {
        Problem::NoSuchProfile
    } else {
        Problem::ConnectFailed
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ID: &str = "51e53f2a-87c1-4f36-abe4-0c12357bcddc";

    #[test]
    fn rows_keep_escaped_characters() {
        let row = parse_row(&format!(r"{ID}:wireguard:17:activated:/etc/x:a\:b\\c")).unwrap();
        assert_eq!(
            (row.name.as_str(), row.state, row.last_used),
            (r"a:b\c", State::On, 17)
        );
    }

    #[test]
    fn rows_skip_other_connections() {
        assert_eq!(
            parse_row(&format!("{ID}:tun:0:activated:/etc/x:tailscale0")),
            None
        );
        assert_eq!(
            parse_row(&format!("{ID}:wireguard:0:activated:/run/x:wg0")),
            None
        );
        assert_eq!(parse_row(""), None);
    }

    #[test]
    fn failures_are_told_apart() {
        for (message, problem) in [
            (
                "activation failed: Could not find source connection.",
                Problem::Offline,
            ),
            ("activation failed: No valid secrets", Problem::LoginFailed),
            (
                "activation failed: The connection attempt timed out",
                Problem::Unreachable,
            ),
            ("Error: Timeout expired (30 seconds)", Problem::Unreachable),
            ("Error: unknown connection 'x'.", Problem::NoSuchProfile),
            (
                "The VPN service stopped unexpectedly",
                Problem::ConnectFailed,
            ),
        ] {
            assert_eq!(connect_problem(message), problem, "{message}");
        }
    }
}

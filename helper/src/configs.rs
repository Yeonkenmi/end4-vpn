//! Keeps the text of each imported config, so it can be edited later. NetworkManager can't give the
//! original back. For profiles without a kept text, it is rebuilt from their settings.
//!
//! The text holds private keys, so only this user can open the files.

use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::PathBuf;

use crate::Problem;
use crate::network_manager::{data_home, is_uuid, option, output, show};

fn path(uuid: &str) -> Option<PathBuf> {
    // The name becomes part of a path
    is_uuid(uuid).then(|| Some(data_home()?.join("end4-vpn/configs").join(uuid)))?
}

pub(crate) fn save(uuid: &str, config: &[u8]) -> io::Result<()> {
    let path = path(uuid).ok_or(io::ErrorKind::NotFound)?;
    if let Some(folder) = path.parent() {
        DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(folder)?;
    }
    OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)?
        .write_all(config)
}

const REBUILT: &str = "# Rebuilt from NetworkManager. Comments in the original file are gone.\n";

/// The config as it was imported, or else one with the same settings. Empty if there is neither.
pub fn read(uuid: &str) -> Result<String, Problem> {
    let path = path(uuid).ok_or(Problem::NoSuchProfile)?;
    if let Ok(text) = fs::read_to_string(path) {
        return Ok(text);
    }
    let kind = output(&["-g", "connection.type", "connection", "show", "uuid", uuid]);
    let text = match kind.as_deref() {
        Some("vpn") => rebuild_openvpn(uuid),
        Some("wireguard") => rebuild_wireguard(uuid),
        _ => None,
    };
    Ok(text.map_or_else(String::new, |text| format!("{REBUILT}{text}")))
}

fn rebuild_openvpn(uuid: &str) -> Option<String> {
    let export = output(&["connection", "export", "uuid", uuid])?;
    let mut text = String::new();
    let mut blocks = String::new();
    for line in export.lines() {
        let mut words = line.splitn(2, ' ');
        let (name, value) = (words.next()?, words.next().unwrap_or(""));
        match name {
            // Not from the config: NetworkManager adds these for its own way of running openvpn
            "script-security" | "user" | "group" => {}
            "ca" | "cert" | "key" | "tls-auth" | "tls-crypt" => match read_quoted(value) {
                Some((content, rest)) => {
                    if name == "tls-auth" && !rest.is_empty() {
                        text += &format!("key-direction {rest}\n");
                    }
                    blocks += &format!("<{name}>\n{}\n</{name}>\n", content.trim_end());
                }
                None => text += &format!("{line}\n"),
            },
            _ => text += &format!("{line}\n"),
        }
    }
    // The export leaves this one out
    if let Some(auth) = option(&show(uuid, "vpn.data")?, "auth") {
        text += &format!("auth {auth}\n");
    }
    Some(text + &blocks)
}

/// Reads the file named in `'/path' rest`, and returns what follows the name too.
fn read_quoted(value: &str) -> Option<(String, &str)> {
    let (path, rest) = value.strip_prefix('\'')?.split_once('\'')?;
    Some((fs::read_to_string(path).ok()?, rest.trim()))
}

fn rebuild_wireguard(uuid: &str) -> Option<String> {
    let settings = show(
        uuid,
        "wireguard.private-key,wireguard.listen-port,wireguard.mtu,ipv4.addresses,ipv6.addresses,\
         ipv4.dns,ipv6.dns,ipv4.dns-search,ipv6.dns-search,wireguard.peers",
    )?;
    let values: Vec<&str> = settings.lines().collect();
    let &[
        key,
        port,
        mtu,
        address4,
        address6,
        dns4,
        dns6,
        search4,
        search6,
        peers,
    ] = values.as_slice()
    else {
        return None;
    };
    if key.is_empty() {
        return None;
    }
    let join = |parts: &[&str]| {
        let parts: Vec<_> = parts
            .iter()
            .filter(|part| !part.is_empty())
            .copied()
            .collect();
        parts.join(",")
    };

    let mut text = String::from("[Interface]\n");
    let mut line = |name: &str, value: &str| {
        if !value.is_empty() && value != "0" {
            text += &format!("{name} = {value}\n");
        }
    };
    line("PrivateKey", key);
    line("Address", &join(&[address4, address6]));
    line("DNS", &join(&[dns4, dns6, search4, search6]));
    line("ListenPort", port);
    line("MTU", mtu);
    for peer in peers.split(", ").filter(|peer| !peer.is_empty()) {
        let mut words = peer.split(' ');
        text += &format!("\n[Peer]\nPublicKey = {}\n", words.next()?);
        for (name, value) in words.filter_map(|word| word.split_once('=')) {
            let name = match name {
                "preshared-key" => "PresharedKey",
                "endpoint" => "Endpoint",
                "allowed-ips" => "AllowedIPs",
                "persistent-keepalive" => "PersistentKeepalive",
                _ => continue,
            };
            text += &format!("{name} = {}\n", value.replace(';', ", "));
        }
    }
    Some(text)
}

pub(crate) fn delete(uuid: &str) -> io::Result<()> {
    let path = path(uuid).ok_or(io::ErrorKind::NotFound)?;
    match fs::remove_file(path) {
        Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error),
        _ => Ok(()),
    }
}

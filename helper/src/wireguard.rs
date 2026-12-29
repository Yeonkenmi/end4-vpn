use std::net::{IpAddr, Ipv6Addr};

use crate::{Kind, Problem, Report};

/// wg-quick runs these as root shell commands.
const HOOKS: [&str; 4] = ["PreUp", "PostUp", "PreDown", "PostDown"];

/// Every text field has been checked: none can contain spaces, commas, or line breaks.
#[derive(Default)]
pub struct Config {
    pub private_key: String,
    pub addresses: Vec<(IpAddr, u8)>,
    pub dns: Vec<IpAddr>,
    pub search: Vec<String>,
    pub listen_port: Option<u16>,
    pub mtu: Option<u16>,
    pub peers: Vec<Peer>,
}

#[derive(Default)]
pub struct Peer {
    pub public_key: String,
    pub preshared_key: Option<String>,
    pub endpoint: Option<String>,
    pub allowed_ips: Vec<(IpAddr, u8)>,
    pub keepalive: Option<u16>,
}

fn meaningful_lines(text: &str) -> impl Iterator<Item = &str> {
    text.lines()
        .map(|line| line.split('#').next().unwrap_or("").trim())
        .filter(|line| !line.is_empty())
}

pub fn looks_like(text: &str) -> bool {
    meaningful_lines(text).next().is_some_and(|line| {
        line.eq_ignore_ascii_case("[interface]") || line.eq_ignore_ascii_case("[peer]")
    })
}

pub fn inspect(text: &str) -> Result<Report, Problem> {
    parse(text)?;
    Ok(Report {
        kind: Kind::WireGuard,
        needs_login: false,
        external_files: Vec::new(),
    })
}

pub fn parse(text: &str) -> Result<Config, Problem> {
    let mut config = Config::default();

    for line in meaningful_lines(text) {
        if line.eq_ignore_ascii_case("[interface]") {
            // One Interface section always comes first; a second one would be ambiguous.
            if !config.peers.is_empty() {
                return Err(Problem::Invalid("Interface"));
            }
            continue;
        }
        if line.eq_ignore_ascii_case("[peer]") {
            config.peers.push(Peer::default());
            continue;
        }

        let section = if config.peers.is_empty() {
            "Interface"
        } else {
            "Peer"
        };
        let (name, value) = line.split_once('=').ok_or(Problem::Invalid(section))?;
        let (name, value) = (name.trim().to_ascii_lowercase(), value.trim());
        if let Some(hook) = HOOKS
            .into_iter()
            .find(|hook| name.eq_ignore_ascii_case(hook))
        {
            return Err(Problem::Blocked(hook));
        }
        match config.peers.last_mut() {
            None => interface_option(&mut config, &name, value)?,
            Some(peer) => peer_option(peer, &name, value)?,
        }
    }

    if config.private_key.is_empty() {
        return Err(Problem::Missing("PrivateKey"));
    }
    if config.addresses.is_empty() {
        return Err(Problem::Missing("Address"));
    }
    if config.peers.is_empty() {
        return Err(Problem::Missing("Peer"));
    }
    if config.peers.iter().any(|peer| peer.public_key.is_empty()) {
        return Err(Problem::Missing("PublicKey"));
    }
    Ok(config)
}

fn interface_option(config: &mut Config, name: &str, value: &str) -> Result<(), Problem> {
    match name {
        "privatekey" => config.private_key = key(value).ok_or(Problem::Invalid("PrivateKey"))?,
        "address" => config
            .addresses
            .extend(networks(value).ok_or(Problem::Invalid("Address"))?),
        "listenport" => {
            config.listen_port = Some(value.parse().map_err(|_| Problem::Invalid("ListenPort"))?);
        }
        "mtu" => config.mtu = Some(value.parse().map_err(|_| Problem::Invalid("MTU"))?),
        "dns" => {
            for item in value.split(',').map(str::trim) {
                match item.parse() {
                    Ok(address) => config.dns.push(address),
                    Err(_) if is_host(item) => config.search.push(item.to_owned()),
                    Err(_) => return Err(Problem::Invalid("DNS")),
                }
            }
        }
        "table" if !value.eq_ignore_ascii_case("auto") => {
            return Err(Problem::Unsupported("Table"));
        }
        "fwmark" => return Err(Problem::Unsupported("FwMark")),
        _ => {}
    }
    Ok(())
}

fn peer_option(peer: &mut Peer, name: &str, value: &str) -> Result<(), Problem> {
    match name {
        "publickey" => peer.public_key = key(value).ok_or(Problem::Invalid("PublicKey"))?,
        "presharedkey" => {
            peer.preshared_key = Some(key(value).ok_or(Problem::Invalid("PresharedKey"))?);
        }
        "endpoint" => {
            if !is_endpoint(value) {
                return Err(Problem::Invalid("Endpoint"));
            }
            peer.endpoint = Some(value.to_owned());
        }
        "allowedips" if !value.is_empty() => {
            peer.allowed_ips
                .extend(networks(value).ok_or(Problem::Invalid("AllowedIPs"))?);
        }
        "persistentkeepalive" if !value.eq_ignore_ascii_case("off") => {
            peer.keepalive = Some(
                value
                    .parse()
                    .map_err(|_| Problem::Invalid("PersistentKeepalive"))?,
            );
        }
        _ => {}
    }
    Ok(())
}

/// 32 bytes in base64 are always 43 characters and one `=`.
fn key(value: &str) -> Option<String> {
    let body = value.strip_suffix('=')?;
    let valid = body.len() == 43
        && body
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'+' || b == b'/');
    valid.then(|| value.to_owned())
}

fn networks(value: &str) -> Option<Vec<(IpAddr, u8)>> {
    value.split(',').map(|item| network(item.trim())).collect()
}

fn network(value: &str) -> Option<(IpAddr, u8)> {
    let (address, prefix) = match value.split_once('/') {
        Some((address, prefix)) => (address, Some(prefix)),
        None => (value, None),
    };
    let address: IpAddr = address.parse().ok()?;
    let longest = if address.is_ipv4() { 32 } else { 128 };
    let prefix = prefix.map_or(Some(longest), |prefix| prefix.parse().ok())?;
    (prefix <= longest).then_some((address, prefix))
}

fn is_endpoint(value: &str) -> bool {
    let Some((host, port)) = value.rsplit_once(':') else {
        return false;
    };
    let host_ok = match host
        .strip_prefix('[')
        .and_then(|rest| rest.strip_suffix(']'))
    {
        Some(address) => address.parse::<Ipv6Addr>().is_ok(),
        None => is_host(host),
    };
    host_ok && port.parse::<u16>().is_ok_and(|port| port != 0)
}

fn is_host(value: &str) -> bool {
    !value.is_empty()
        && !value.starts_with('-')
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-' | b'_'))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn looks_like_checks_only_the_first_real_line() {
        assert!(looks_like("# my server\n\n [Interface] \n"));
        assert!(looks_like("[PEER]\n"));
        assert!(!looks_like("client\n[Interface]\n"));
        assert!(!looks_like("# [Interface]\n"));
    }

    #[test]
    fn network_fills_in_the_missing_prefix() {
        assert_eq!(network("10.0.0.2"), Some(("10.0.0.2".parse().unwrap(), 32)));
        assert_eq!(network("fd00::2"), Some(("fd00::2".parse().unwrap(), 128)));
        assert_eq!(
            network("10.0.0.0/8"),
            Some(("10.0.0.0".parse().unwrap(), 8))
        );
        assert_eq!(network("10.0.0.0/33"), None);
        assert_eq!(network("10.0.0.0/"), None);
    }

    #[test]
    fn endpoint_accepts_names_and_both_address_kinds() {
        for good in [
            "vpn.example.com:51820",
            "192.0.2.1:1",
            "[2001:db8::1]:51820",
        ] {
            assert!(is_endpoint(good), "{good}");
        }
        for bad in [
            "",
            ":1",
            "host",
            "host:0",
            "host:99999",
            "2001:db8::1:51820",
            "[host]:1",
            "a b:1",
        ] {
            assert!(!is_endpoint(bad), "{bad}");
        }
    }
}

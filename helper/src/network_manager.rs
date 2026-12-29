//! Saves and removes profiles through nmcli.
//!
//! nmcli's own error text can quote the value it rejected, private keys included, so it is never
//! passed on.

use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Read, Write};
use std::net::IpAddr;
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};

use crate::wireguard::{self, Config};
use crate::{Kind, Problem, configs, inspect};

/// Marks the temporary names, and with them the certificate files nmcli unpacks.
const PREFIX: &str = "e4vpn-";
const MAX_NAME: usize = 64;

#[derive(Debug, PartialEq, Eq)]
pub struct Saved {
    pub uuid: String,
    pub needs_login: bool,
}

pub struct Login<'a> {
    pub user: &'a str,
    pub password: &'a str,
}

impl<'a> Login<'a> {
    /// Takes the login from the first two lines, and returns what follows them.
    pub fn read(input: &'a [u8]) -> Result<(Self, &'a [u8]), Problem> {
        let mut parts = input.splitn(3, |&b| b == b'\n');
        let mut line = || {
            let text = str::from_utf8(parts.next()?).ok()?;
            (!text.trim().is_empty() && !text.contains(char::is_control)).then_some(text)
        };
        let (user, password) = line().zip(line()).ok_or(Problem::BadLogin)?;
        Ok((Self { user, password }, parts.next().unwrap_or_default()))
    }
}

/// Saves a config as a new profile without connecting it.
pub fn import(
    input: &[u8],
    name: &str,
    all_traffic: bool,
    login: Option<&Login>,
) -> Result<Saved, Problem> {
    let name = check_name(name)?;
    let report = inspect(input)?;
    if let Some(option) = report.external_files.first() {
        return Err(Problem::NeedsFile(option));
    }

    // Unique, and short enough to double as a network interface name.
    let id = format!("{PREFIX}{}", random_hex().map_err(|_| Problem::SaveFailed)?);
    match report.kind {
        // `nmcli connection import` would switch a WireGuard profile on at once.
        Kind::WireGuard => {
            let text = str::from_utf8(input).map_err(|_| Problem::NotText)?;
            let config = wireguard::parse(text.trim_start_matches('\u{feff}'))?;
            save_wireguard(&config, &id)?;
        }
        Kind::OpenVpn => save_openvpn(input, &id)?,
    }

    let uuid = output(&["-g", "connection.uuid", "connection", "show", "id", &id])
        .filter(|uuid| is_uuid(uuid))
        .ok_or(Problem::SaveFailed)?;

    let mut settings = vec!["connection.id", name, "connection.autoconnect", "no"];
    if report.kind == Kind::OpenVpn {
        settings.extend(route(all_traffic));
    }
    let args = [
        &["connection", "modify", "uuid", &uuid],
        settings.as_slice(),
    ]
    .concat();
    let finished = login
        .filter(|_| report.needs_login)
        .map_or(Ok(()), |login| save_login(&uuid, login))
        .and_then(|()| output(&args).ok_or(Problem::SaveFailed))
        .and_then(|_| configs::save(&uuid, input).map_err(|_| Problem::SaveFailed));
    if let Err(problem) = finished {
        let _ = remove(&uuid);
        return Err(problem);
    }
    Ok(Saved {
        uuid,
        needs_login: report.needs_login,
    })
}

/// Changes a profile that is off, and returns its UUID, which is new if the config changed.
///
/// An empty config means the old one stays. Without a login the saved one stays.
pub fn edit(
    uuid: &str,
    config: &[u8],
    name: &str,
    all_traffic: bool,
    login: Option<&Login>,
) -> Result<String, Problem> {
    let name = check_name(name)?;
    check_off(uuid)?;
    if config.is_empty() || config == configs::read(uuid)?.as_bytes() {
        if let Some(login) = login {
            save_login(uuid, login)?;
        }
        let mut args = vec!["connection", "modify", "uuid", uuid, "connection.id", name];
        let kind = output(&["-g", "connection.type", "connection", "show", "uuid", uuid]);
        if kind.as_deref() == Some("vpn") {
            args.extend(route(all_traffic));
        }
        return output(&args)
            .map(|_| uuid.to_owned())
            .ok_or(Problem::SaveFailed);
    }

    // The old profile only goes once the new one is there
    let saved = if login.is_none() && inspect(config)?.needs_login {
        let (user, password) = saved_login(uuid).ok_or(Problem::BadLogin)?;
        let login = Login {
            user: &user,
            password: &password,
        };
        import(config, name, all_traffic, Some(&login))?
    } else {
        import(config, name, all_traffic, login)?
    };
    match remove(uuid) {
        Err(problem) if exists(uuid) => {
            let _ = remove(&saved.uuid);
            Err(problem)
        }
        _ => Ok(saved.uuid),
    }
}

fn check_name(name: &str) -> Result<&str, Problem> {
    let name = name.trim();
    if name.is_empty() || name.chars().count() > MAX_NAME || name.chars().any(char::is_control) {
        return Err(Problem::BadName);
    }
    Ok(name)
}

fn route(all_traffic: bool) -> [&'static str; 4] {
    let own_network_only = if all_traffic { "no" } else { "yes" };
    [
        "ipv4.never-default",
        own_network_only,
        "ipv6.never-default",
        own_network_only,
    ]
}

fn exists(uuid: &str) -> bool {
    output(&["-g", "connection.uuid", "connection", "show", "uuid", uuid]).is_some()
}

/// The sidebar checks this too, but the VPN may have been turned on in a terminal since.
fn check_off(uuid: &str) -> Result<(), Problem> {
    if !is_uuid(uuid) || !exists(uuid) {
        return Err(Problem::NoSuchProfile);
    }
    let state = output(&["-g", "GENERAL.STATE", "connection", "show", "uuid", uuid]);
    if state.is_some_and(|state| ["activating", "activated"].contains(&state.as_str())) {
        return Err(Problem::StillOn);
    }
    Ok(())
}

/// Deletes a profile, its config, and the certificate files that were unpacked for it.
pub fn remove(uuid: &str) -> Result<(), Problem> {
    check_off(uuid)?;
    let data = output(&[
        "--escape",
        "no",
        "-g",
        "vpn.data",
        "connection",
        "show",
        "uuid",
        uuid,
    ])
    .ok_or(Problem::NoSuchProfile)?;
    output(&["connection", "delete", "uuid", uuid]).ok_or(Problem::RemoveFailed)?;

    // One that can't be deleted should not keep the others
    let mut result = configs::delete(uuid);
    for file in certificate_files(&data) {
        result = result.and(fs::remove_file(file));
    }
    result.map_err(|_| Problem::RemoveFailed)
}

fn save_openvpn(input: &[u8], id: &str) -> Result<(), Problem> {
    let folder = PrivateFolder::create(id).map_err(|_| Problem::SaveFailed)?;
    let file = folder.0.join(format!("{id}.ovpn"));
    OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&file)
        .and_then(|mut handle| handle.write_all(input))
        .map_err(|_| Problem::SaveFailed)?;

    let result = nmcli(&["connection", "import", "type", "openvpn", "file"])
        .arg(&file)
        .output()
        .map_err(|_| Problem::NoNetworkManager)?;
    if result.status.success() {
        return Ok(());
    }
    if String::from_utf8_lossy(&result.stderr).contains("unknown VPN plugin") {
        return Err(Problem::NoOpenVpnPlugin);
    }
    Err(Problem::SaveFailed)
}

fn save_wireguard(config: &Config, id: &str) -> Result<(), Problem> {
    run_editor(
        &["type", "wireguard", "con-name", id],
        &editor_script(config, id),
    )
}

fn save_login(uuid: &str, login: &Login) -> Result<(), Problem> {
    let escape = |text: &str| text.replace('\\', "\\\\").replace(',', "\\,");
    // Without password-flags=0 the password would be silently dropped.
    let script = format!(
        "set vpn.data username={}\nset vpn.data password-flags=0\nset vpn.secrets password={}\nsave persistent\nquit\nyes\n",
        escape(login.user),
        escape(login.password)
    );
    run_editor(&["uuid", uuid], &script)?;
    let data = output(&["-g", "vpn.data", "connection", "show", "uuid", uuid]);
    data.filter(|data| data.contains("password-flags = 0"))
        .map(|_| ())
        .ok_or(Problem::SaveFailed)
}

/// The username and password NetworkManager has for a profile.
fn saved_login(uuid: &str) -> Option<(String, String)> {
    let user = option(&show(uuid, "vpn.data")?, "username")?;
    let password = option(&show(uuid, "vpn.secrets")?, "password")?;
    Some((user, password))
}

/// Settings of a profile exactly as nmcli prints them, one per line, secrets included.
pub(crate) fn show(uuid: &str, settings: &str) -> Option<String> {
    let options = ["--escape", "no", "-s", "-g", settings];
    let args = [&options[..], &["connection", "show", "uuid", uuid]].concat();
    let result = nmcli(&args).output().ok()?;
    result
        .status
        .success()
        .then(|| String::from_utf8(result.stdout).ok())?
}

/// Finds one value in `a = 1, b = 2`. A comma inside a value is written as `\,`, and a backslash
/// as `\\` where it could be mistaken for the start of that.
pub(crate) fn option(list: &str, name: &str) -> Option<String> {
    let mut entries = vec![String::new()];
    let mut chars = list.strip_suffix('\n').unwrap_or(list).chars().peekable();
    while let Some(c) = chars.next() {
        let next = chars.peek().copied();
        match (c, next) {
            ('\\', Some('\\' | ',')) => entries.last_mut()?.extend(chars.next()),
            (',', Some(' ')) => {
                chars.next();
                entries.push(String::new());
            }
            _ => entries.last_mut()?.push(c),
        }
    }
    entries
        .iter()
        .find_map(|entry| entry.strip_prefix(name)?.strip_prefix(" = "))
        .map(str::to_owned)
}

/// Runs nmcli's editor. The script goes over stdin: command-line arguments are visible to every
/// user on the computer.
///
/// Right after saving, the editor can still think there are unsaved changes and ask before it
/// quits. Scripts end with "yes" for that, so success here does not prove anything was saved:
/// callers have to look.
fn run_editor(target: &[&str], script: &str) -> Result<(), Problem> {
    let mut child = nmcli(&[&["connection", "edit"], target].concat())
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| Problem::NoNetworkManager)?;
    let sent = child
        .stdin
        .take()
        .map(|mut stdin| stdin.write_all(script.as_bytes()));
    match (sent, child.wait()) {
        (Some(Ok(())), Ok(status)) if status.success() => Ok(()),
        _ => Err(Problem::SaveFailed),
    }
}

fn editor_script(config: &Config, id: &str) -> String {
    let mut lines = vec![
        "set connection.autoconnect no".to_owned(),
        format!("set connection.interface-name {id}"),
        format!("set wireguard.private-key {}", config.private_key),
    ];
    if let Some(port) = config.listen_port {
        lines.push(format!("set wireguard.listen-port {port}"));
    }
    if let Some(mtu) = config.mtu {
        lines.push(format!("set wireguard.mtu {mtu}"));
    }
    let peers = config.peers.iter().map(|peer| {
        let mut words = vec![peer.public_key.clone()];
        if let Some(key) = &peer.preshared_key {
            words.push(format!("preshared-key={key}"));
            words.push("preshared-key-flags=0".to_owned());
        }
        if let Some(endpoint) = &peer.endpoint {
            words.push(format!("endpoint={endpoint}"));
        }
        if !peer.allowed_ips.is_empty() {
            words.push(format!(
                "allowed-ips={}",
                join_networks(&peer.allowed_ips, ";")
            ));
        }
        if let Some(seconds) = peer.keepalive {
            words.push(format!("persistent-keepalive={seconds}"));
        }
        words.join(" ")
    });
    lines.push(format!(
        "set wireguard.peers {}",
        peers.collect::<Vec<_>>().join(", ")
    ));

    let mut search = config.search.join(",");
    for (family, wanted) in [
        ("ipv4", IpAddr::is_ipv4 as fn(&IpAddr) -> bool),
        ("ipv6", IpAddr::is_ipv6),
    ] {
        let addresses: Vec<_> = config
            .addresses
            .iter()
            .filter(|(address, _)| wanted(address))
            .copied()
            .collect();
        if addresses.is_empty() {
            // NetworkManager refuses DNS servers for a family that is switched off.
            lines.push(format!("set {family}.method disabled"));
            continue;
        }
        // The method goes first, or the editor stops to ask about it.
        lines.push(format!("set {family}.method manual"));
        lines.push(format!(
            "set {family}.addresses {}",
            join_networks(&addresses, ",")
        ));
        let dns: Vec<_> = config
            .dns
            .iter()
            .filter(|a| wanted(a))
            .map(IpAddr::to_string)
            .collect();
        if !dns.is_empty() {
            lines.push(format!("set {family}.dns {}", dns.join(",")));
        }
        if !search.is_empty() {
            lines.push(format!(
                "set {family}.dns-search {}",
                std::mem::take(&mut search)
            ));
        }
    }
    lines.extend([
        "save persistent".to_owned(),
        "quit".to_owned(),
        "yes".to_owned(),
        String::new(),
    ]);
    lines.join("\n")
}

fn join_networks(networks: &[(IpAddr, u8)], separator: &str) -> String {
    let items: Vec<_> = networks
        .iter()
        .map(|(ip, prefix)| format!("{ip}/{prefix}"))
        .collect();
    items.join(separator)
}

pub(crate) fn nmcli(args: &[&str]) -> Command {
    let mut command = Command::new("nmcli");
    command.env("LC_ALL", "C").args(args).stdin(Stdio::null());
    command
}

/// What nmcli printed, or nothing if it failed.
pub(crate) fn output(args: &[&str]) -> Option<String> {
    let Output { status, stdout, .. } = nmcli(args).output().ok()?;
    status
        .success()
        .then(|| String::from_utf8_lossy(&stdout).trim().to_owned())
}

pub(crate) fn is_uuid(text: &str) -> bool {
    text.len() == 36 && text.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-')
}

pub(crate) fn data_home() -> Option<PathBuf> {
    std::env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .or_else(|| Some(PathBuf::from(std::env::var_os("HOME")?).join(".local/share")))
}

/// Files named in `vpn.data`, limited to ones an import by this program created.
fn certificate_files(vpn_data: &str) -> Vec<PathBuf> {
    let Some(data_home) = data_home() else {
        return Vec::new();
    };
    let folder = data_home.join("networkmanagement/certificates/nm-openvpn");
    let mut files: Vec<PathBuf> = vpn_data
        .split(", ")
        .filter_map(|entry| entry.split_once(" = "))
        .map(|(_, value)| PathBuf::from(value))
        .filter(|path| path.parent() == Some(folder.as_path()))
        .filter(|path| {
            path.file_name()
                .is_some_and(|n| n.to_string_lossy().starts_with(PREFIX))
        })
        .filter(|path| path.is_file())
        .collect();
    files.sort();
    files.dedup();
    files
}

fn random_hex() -> io::Result<String> {
    let mut bytes = [0; 4];
    fs::File::open("/dev/urandom")?.read_exact(&mut bytes)?;
    Ok(format!("{:08x}", u32::from_ne_bytes(bytes)))
}

/// A folder only this user can open, deleted again when it goes out of scope.
struct PrivateFolder(PathBuf);

impl PrivateFolder {
    fn create(name: &str) -> io::Result<Self> {
        // In memory and private to the user, unlike /tmp.
        let base = std::env::var_os("XDG_RUNTIME_DIR").ok_or(io::ErrorKind::NotFound)?;
        let path = Path::new(&base).join(name);
        DirBuilder::new().mode(0o700).create(&path)?;
        Ok(Self(path))
    }
}

impl Drop for PrivateFolder {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

#[cfg(test)]
mod tests {
    use super::option;

    #[test]
    fn options_keep_commas_and_backslashes() {
        let list = "ca = /x, username = us\\, er\\x = y\n";
        assert_eq!(option(list, "username").unwrap(), r"us, er\x = y");
        assert_eq!(option("password = a \n", "password").unwrap(), "a ");
        let list = r"password = a\\\,b\\, x = 1";
        assert_eq!(option(list, "password").unwrap(), r"a\,b\");
        assert_eq!(option("cert-pass = x", "pass"), None);
        assert_eq!(option("", "password"), None);
    }
}

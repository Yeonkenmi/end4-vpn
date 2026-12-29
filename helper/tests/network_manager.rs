//! System tests against a real NetworkManager. Only run through tests/sandbox.sh.

use std::io::Write;
use std::path::Path;
use std::process::{Command, Stdio};

const CERTS: &str = "/root/.local/share/networkmanagement/certificates/nm-openvpn";

fn sandboxed() {
    assert!(
        std::env::var_os("END4_VPN_SANDBOX").is_some(),
        "run this through tests/sandbox.sh"
    );
}

fn key(letter: &str) -> String {
    letter.repeat(42) + "A="
}

fn wireguard() -> String {
    format!(
        "[Interface]\nPrivateKey = {}\nAddress = 10.9.0.2/32, fd00::2/128\nDNS = 10.9.0.1, corp.example\nMTU = 1380\n\
         [Peer]\nPublicKey = {}\nPresharedKey = {}\nEndpoint = 192.0.2.1:51820\nAllowedIPs = 0.0.0.0/0, ::/0\nPersistentKeepalive = 25\n",
        key("k"),
        key("p"),
        key("s")
    )
}

fn openvpn(extra: &str) -> String {
    format!(
        "client\ndev tun\nproto udp4\nremote 192.0.2.1 1337\n{extra}\n<ca>\n-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n</ca>\n"
    )
}

fn helper(args: &[&str], input: &str) -> (Option<i32>, String) {
    let mut child = Command::new(env!("CARGO_BIN_EXE_end4-vpn-helper"))
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let _ = child.stdin.take().unwrap().write_all(input.as_bytes());
    let output = child.wait_with_output().unwrap();
    let text = String::from_utf8([output.stdout, output.stderr].concat()).unwrap();
    assert!(!text.contains(&key("k")), "private key leaked: {text}");
    (output.status.code(), text)
}

fn import(args: &[&str], input: &str) -> String {
    let (code, out) = helper(args, input);
    assert_eq!(code, Some(0), "{out}");
    let uuid = out
        .split("\"uuid\":\"")
        .nth(1)
        .unwrap()
        .split('"')
        .next()
        .unwrap();
    assert_eq!(uuid.len(), 36, "{out}");
    uuid.to_owned()
}

fn nmcli(args: &[&str]) -> String {
    let output = Command::new("nmcli").args(args).output().unwrap();
    String::from_utf8(output.stdout).unwrap().trim().to_owned()
}

fn field(uuid: &str, name: &str) -> String {
    nmcli(&[
        "--escape",
        "no",
        "-g",
        name,
        "connection",
        "show",
        "uuid",
        uuid,
    ])
}

fn files_in(dir: &str) -> usize {
    Path::new(dir)
        .read_dir()
        .map_or(0, |entries| entries.count())
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn wireguard_is_saved_but_not_started() {
    sandboxed();
    let uuid = import(&["import", "My server"], &wireguard());
    std::thread::sleep(std::time::Duration::from_secs(1));

    assert_eq!(field(&uuid, "connection.id"), "My server");
    assert_eq!(field(&uuid, "connection.autoconnect"), "no");
    assert_eq!(
        nmcli(&["-t", "-f", "UUID", "connection", "show", "--active"])
            .matches(&uuid)
            .count(),
        0
    );
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn wireguard_settings_survive_the_import() {
    sandboxed();
    let uuid = import(&["import", "wg"], &wireguard());

    assert_eq!(
        nmcli(&[
            "-s",
            "-g",
            "wireguard.private-key",
            "connection",
            "show",
            "uuid",
            &uuid
        ]),
        key("k")
    );
    assert_eq!(field(&uuid, "ipv4.addresses"), "10.9.0.2/32");
    assert_eq!(field(&uuid, "ipv6.addresses"), "fd00::2/128");
    assert_eq!(field(&uuid, "ipv4.dns"), "10.9.0.1");
    assert_eq!(field(&uuid, "ipv4.dns-search"), "corp.example");
    assert_eq!(field(&uuid, "wireguard.mtu"), "1380");
    let peers = field(&uuid, "wireguard.peers");
    for part in [
        key("p").as_str(),
        "endpoint=192.0.2.1:51820",
        "allowed-ips=0.0.0.0/0;::/0",
        "persistent-keepalive=25",
    ] {
        assert!(peers.contains(part), "{part} not in {peers}");
    }
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn imported_wireguard_can_be_turned_on_and_off() {
    sandboxed();
    let config = wireguard().replace("0.0.0.0/0, ::/0", "10.0.0.0/8");
    let uuid = import(&["import", "on-off"], &config);
    let active = || nmcli(&["-t", "-f", "UUID", "connection", "show", "--active"]).contains(&uuid);

    nmcli(&["-w", "10", "connection", "up", "uuid", &uuid]);
    assert!(active());
    nmcli(&["-w", "10", "connection", "down", "uuid", &uuid]);
    assert!(!active());
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn openvpn_only_carries_its_own_network_by_default() {
    sandboxed();
    let uuid = import(&["import", "lab"], &openvpn(""));
    assert_eq!(field(&uuid, "connection.id"), "lab");
    assert_eq!(field(&uuid, "connection.autoconnect"), "no");
    assert_eq!(field(&uuid, "ipv4.never-default"), "yes");
    assert_eq!(field(&uuid, "ipv6.never-default"), "yes");
    assert!(field(&uuid, "vpn.data").contains("remote = 192.0.2.1:1337"));
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn openvpn_can_carry_all_traffic() {
    sandboxed();
    let uuid = import(&["import", "--all-traffic", "everything"], &openvpn(""));
    assert_eq!(field(&uuid, "ipv4.never-default"), "no");
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn openvpn_login_is_reported() {
    sandboxed();
    let (code, out) = helper(&["import", "login"], &openvpn("auth-user-pass"));
    assert_eq!(code, Some(0), "{out}");
    assert!(out.contains("\"needs_login\":true"), "{out}");
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn same_name_twice_keeps_separate_profiles() {
    sandboxed();
    let first = import(&["import", "twin"], &openvpn(""));
    let second = import(&["import", "twin"], &openvpn(""));
    assert_ne!(first, second);
    assert_ne!(field(&first, "vpn.data"), field(&second, "vpn.data"));
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn import_leaves_no_temporary_files() {
    sandboxed();
    import(&["import", "tidy"], &openvpn(""));
    import(&["import", "tidy-wg"], &wireguard());
    assert_eq!(files_in("/run/user"), 0);
    assert!(!Path::new("/root/.nmcli-history").exists());
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn remove_deletes_the_profile_and_its_certificates() {
    sandboxed();
    let before = files_in(CERTS);
    let uuid = import(&["import", "gone"], &openvpn(""));
    assert_eq!(files_in(CERTS), before + 1);

    let (code, out) = helper(&["remove", &uuid], "");
    assert_eq!((code, out.as_str()), (Some(0), "{\"ok\":true}\n"));
    assert_eq!(field(&uuid, "connection.id"), "");
    assert_eq!(files_in(CERTS), before);
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn a_profile_that_is_on_is_not_removed() {
    sandboxed();
    let uuid = import(&["import", "in-use"], &own_network_wireguard());
    ok(&["connect", &uuid]);
    let (code, out) = helper(&["remove", &uuid], "");
    assert_eq!(code, Some(1));
    assert!(out.contains("\"still_on\""), "{out}");
    assert!(listed(&uuid).contains(r#""state":"on""#));

    ok(&["disconnect", &uuid]);
    ok(&["remove", &uuid]);
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn remove_never_deletes_files_it_did_not_create() {
    sandboxed();
    let mine = "/root/mine.pem";
    std::fs::write(mine, "x").unwrap();
    nmcli(&[
        "connection",
        "add",
        "type",
        "vpn",
        "vpn-type",
        "openvpn",
        "con-name",
        "by-hand",
        "vpn.data",
        &format!("ca={mine},remote=192.0.2.1,connection-type=tls"),
    ]);
    let uuid = nmcli(&[
        "-g",
        "connection.uuid",
        "connection",
        "show",
        "id",
        "by-hand",
    ]);
    assert_eq!(uuid.len(), 36);

    assert_eq!(helper(&["remove", &uuid], "").0, Some(0));
    assert!(Path::new(mine).exists());
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn refused_configs_are_not_saved() {
    sandboxed();
    let count = || {
        nmcli(&["-g", "NAME", "connection", "show"])
            .matches("refused")
            .count()
    };
    for config in [
        openvpn("up /tmp/x"),
        openvpn("cert me.crt"),
        wireguard().replace("[Peer]", "PostUp = x\n[Peer]"),
    ] {
        assert_eq!(helper(&["import", "refused"], &config).0, Some(1));
    }
    assert_eq!(count(), 0);
}

fn own_network_wireguard() -> String {
    wireguard().replace("0.0.0.0/0, ::/0", "10.0.0.0/8")
}

fn ok(args: &[&str]) -> String {
    let (code, out) = helper(args, "");
    assert_eq!(code, Some(0), "{out}");
    out
}

/// The part of `list` that describes one profile.
fn listed(uuid: &str) -> String {
    let out = ok(&["list"]);
    let start = out
        .find(&format!("{{\"id\":\"{uuid}\""))
        .unwrap_or_else(|| panic!("{uuid} not in {out}"));
    out[start..].split('}').next().unwrap().to_owned()
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn login_is_stored_exactly() {
    sandboxed();
    let password = r#"p,a=s\s w"d$'é"#;
    let input = format!("us,er\\x\n{password}\n{}", openvpn("auth-user-pass"));
    let (code, out) = helper(&["import", "--login", "with-login"], &input);
    assert_eq!(code, Some(0), "{out}");
    assert!(!out.contains(password));

    let files = Path::new("/etc/NetworkManager/system-connections")
        .read_dir()
        .unwrap();
    let saved = files
        .map(|file| std::fs::read_to_string(file.unwrap().path()).unwrap())
        .find(|text| text.contains("id=with-login\n"))
        .unwrap();
    // The keyfile format doubles backslashes
    assert!(saved.contains("username=us,er\\\\x\n"), "username differs");
    assert!(
        saved.contains(&format!("password={}\n", password.replace('\\', "\\\\"))),
        "password differs"
    );
    assert!(saved.contains("password-flags=0\n"));
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn list_describes_profiles() {
    sandboxed();
    let odd = r#"a "b":c\d é"#;
    let vpn = import(&["import", odd], &openvpn(""));
    let entry = listed(&vpn);
    assert!(
        entry.contains(r#""name":"a \"b\":c\\d é","type":"OpenVPN","state":"off""#),
        "{entry}"
    );
    assert!(entry.contains(r#""split_only":true"#), "{entry}");

    let wg = import(&["import", "list-wg"], &own_network_wireguard());
    assert!(listed(&wg).contains(r#""type":"WireGuard","state":"off","address":"""#));
    ok(&["connect", &wg]);
    // NetworkManager fills in the address up to half a second later
    let mut entry = listed(&wg);
    for _ in 0..30 {
        if entry.contains("10.9.0.2") {
            break;
        }
        std::thread::sleep(std::time::Duration::from_millis(100));
        entry = listed(&wg);
    }
    assert!(
        entry.contains(r#""state":"on","address":"10.9.0.2""#),
        "{entry}"
    );
    assert!(!entry.contains(r#""last_used":0"#), "{entry}");
    ok(&["disconnect", &wg]);
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn connecting_one_turns_off_the_other() {
    sandboxed();
    let first = import(&["import", "one"], &own_network_wireguard());
    let second = import(&["import", "two"], &own_network_wireguard());
    ok(&["connect", &first]);
    ok(&["connect", &second]);
    assert!(listed(&first).contains(r#""state":"off""#));
    assert!(listed(&second).contains(r#""state":"on""#));
    ok(&["disconnect", &second]);
    assert!(listed(&second).contains(r#""state":"off""#));
    // Already off is not an error
    ok(&["disconnect", &second]);
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn tunnels_made_outside_network_manager_are_left_alone() {
    sandboxed();
    let ip = |args: &[&str]| assert!(Command::new("ip").args(args).status().unwrap().success());
    ip(&["link", "add", "byhand", "type", "wireguard"]);
    ip(&["addr", "add", "10.77.0.1/32", "dev", "byhand"]);
    ip(&["link", "set", "byhand", "up"]);
    std::thread::sleep(std::time::Duration::from_secs(1));

    assert!(!ok(&["list"]).contains("byhand"));
    let uuid = import(&["import", "beside"], &own_network_wireguard());
    ok(&["connect", &uuid]);
    ok(&["disconnect", &uuid]);
    // Not through /sys, which still shows the network outside the sandbox
    ip(&["link", "show", "byhand"]);
    ip(&["link", "del", "byhand"]);
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn connecting_without_a_network_says_so() {
    sandboxed();
    let uuid = import(&["import", "no-network"], &openvpn(""));
    let (code, out) = helper(&["connect", &uuid], "");
    assert_eq!(code, Some(1));
    assert!(out.contains("\"offline\""), "{out}");
    assert!(listed(&uuid).contains(r#""state":"off""#));
}

const CONFIGS: &str = "/root/.local/share/end4-vpn/configs";

fn stored(uuid: &str) -> std::path::PathBuf {
    Path::new(CONFIGS).join(uuid)
}

fn exists(uuid: &str) -> bool {
    !field(uuid, "connection.id").is_empty()
}

/// Edits a profile and returns its UUID afterwards.
fn edit(args: &[&str], input: &str) -> String {
    import(&[&["edit"], args].concat(), input)
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn the_config_is_kept_exactly_and_privately() {
    use std::os::unix::fs::PermissionsExt;
    sandboxed();
    let config = openvpn("# \"my\" é\\ note\r\n\tauth SHA256");
    let uuid = import(&["import", "kept"], &config);

    let mode = |path: &Path| path.metadata().unwrap().permissions().mode() & 0o777;
    assert_eq!(std::fs::read_to_string(stored(&uuid)).unwrap(), config);
    assert_eq!(mode(&stored(&uuid)), 0o600);
    assert_eq!(mode(Path::new(CONFIGS)), 0o700);
    let out = ok(&["config", &uuid]);
    assert!(
        out.contains(r#"# \"my\" é\\ note\u000d\u000a\u0009auth SHA256\u000a"#),
        "{out}"
    );

    ok(&["remove", &uuid]);
    assert!(!stored(&uuid).exists());
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn name_and_route_change_in_place() {
    sandboxed();
    let config = openvpn("");
    let uuid = import(&["import", "before"], &config);
    assert_eq!(edit(&["--all-traffic", &uuid, "after"], &config), uuid);
    assert_eq!(field(&uuid, "connection.id"), "after");
    assert_eq!(field(&uuid, "ipv4.never-default"), "no");
    assert!(listed(&uuid).contains(r#""split_only":false"#));
    assert_eq!(edit(&[&uuid, "after"], &config), uuid);
    assert_eq!(field(&uuid, "ipv6.never-default"), "yes");
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn a_new_config_replaces_the_old_one() {
    sandboxed();
    let before = files_in(CERTS);
    let old = import(&["import", "replace"], &openvpn(""));
    let config = openvpn("").replace("192.0.2.1", "192.0.2.99");
    let new = edit(&[&old, "replaced"], &config);

    assert!(field(&new, "vpn.data").contains("remote = 192.0.2.99:1337"));
    assert_eq!(field(&new, "connection.id"), "replaced");
    assert_eq!(field(&new, "connection.autoconnect"), "no");
    assert_eq!(std::fs::read_to_string(stored(&new)).unwrap(), config);
    assert!(!exists(&old));
    assert!(!stored(&old).exists());
    assert_eq!(files_in(CERTS), before + 1);
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn a_refused_edit_changes_nothing() {
    sandboxed();
    let uuid = import(&["import", "stays"], &openvpn(""));
    let data = field(&uuid, "vpn.data");
    for (name, config, error) in [
        ("other", openvpn("up /tmp/x"), "blocked"),
        ("other", "hello".to_owned(), "unrecognized"),
        ("other", openvpn("auth-user-pass"), "bad_login"),
        (" ", openvpn(""), "bad_name"),
    ] {
        let (code, out) = helper(&["edit", &uuid, name], &config);
        assert_eq!(code, Some(1));
        assert!(out.contains(error), "{out}");
    }
    assert_eq!(field(&uuid, "connection.id"), "stays");
    assert_eq!(field(&uuid, "vpn.data"), data);
    assert!(stored(&uuid).exists());
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn a_profile_that_is_on_is_not_edited() {
    sandboxed();
    let uuid = import(&["import", "busy"], &own_network_wireguard());
    ok(&["connect", &uuid]);
    let (code, out) = helper(&["edit", &uuid, "renamed"], "");
    ok(&["disconnect", &uuid]);
    assert_eq!(code, Some(1));
    assert!(out.contains("still_on"), "{out}");
    assert_eq!(field(&uuid, "connection.id"), "busy");
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn a_new_config_keeps_the_saved_login() {
    sandboxed();
    let secrets = |uuid: &str| {
        let get = |what| {
            let args = [
                "--escape",
                "no",
                "-s",
                "-g",
                what,
                "connection",
                "show",
                uuid,
            ];
            let output = Command::new("nmcli").args(args).output().unwrap();
            String::from_utf8(output.stdout).unwrap()
        };
        let data = get("vpn.data");
        let user = data.split("username = ").nth(1).unwrap().to_owned();
        (user, get("vpn.secrets"))
    };
    let config = openvpn("auth-user-pass");
    let input = format!("us, er\\x = y\np\\,a=s\\s, w\"d:é \n{config}");
    let old = import(&["import", "--login", "login-kept"], &input);
    let before = secrets(&old);
    let config = config.replace("192.0.2.1", "192.0.2.99");
    let new = edit(&[&old, "login-kept"], &config);
    assert_ne!(old, new);
    assert_eq!(secrets(&new), before);

    // And a new login replaces it without touching the rest
    let same = edit(
        &["--login", &new, "login-kept"],
        &format!("me\nother\n{config}"),
    );
    assert_eq!(same, new);
    assert_eq!(secrets(&new), ("me\n".into(), "password = other\n".into()));
    assert!(field(&new, "vpn.data").contains("remote = 192.0.2.99:1337"));
}

#[test]
#[ignore = "needs tests/sandbox.sh"]
fn profiles_from_before_can_still_be_renamed() {
    sandboxed();
    let uuid = import(&["import", "older"], &own_network_wireguard());
    std::fs::remove_file(stored(&uuid)).unwrap();
    assert_eq!(ok(&["config", &uuid]), "{\"ok\":true,\"config\":\"\"}\n");
    assert_eq!(edit(&[&uuid, "newer"], ""), uuid);
    assert_eq!(field(&uuid, "connection.id"), "newer");
}

/// nmcli's editor sometimes claims that a change it just saved is not saved.
#[test]
#[ignore = "needs tests/sandbox.sh"]
fn saving_a_login_works_every_time() {
    sandboxed();
    let input = format!("me\nsecret\n{}", openvpn("auth-user-pass"));
    let failed = (0..40).filter(|_| helper(&["import", "--login", "again"], &input).0 != Some(0));
    assert_eq!(failed.count(), 0);
}

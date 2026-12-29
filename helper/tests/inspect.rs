use end4_vpn_helper::{Kind, Problem, inspect};

const OVPN: &str = "client\ndev tun\nremote vpn.example.com 1194 udp\n<ca>\nFAKE\n</ca>\n";
/// Well-formed but fake. Built here because test.sh refuses anything key-shaped in git.
fn key() -> String {
    "A".repeat(43) + "="
}

fn wg() -> String {
    let key = key();
    format!(
        "[Interface]
PrivateKey = {key}
Address = 10.0.0.2/32

[Peer]
PublicKey = {key}
Endpoint = vpn.example.com:51820
AllowedIPs = 0.0.0.0/0
"
    )
}

fn ovpn_with(line: &str) -> Vec<u8> {
    format!("{OVPN}{line}\n").into_bytes()
}

fn wg_with(line: &str) -> Vec<u8> {
    wg().replace("[Peer]", &format!("{line}\n[Peer]"))
        .into_bytes()
}

#[test]
fn recognizes_openvpn() {
    let report = inspect(OVPN.as_bytes()).unwrap();
    assert_eq!(report.kind, Kind::OpenVpn);
    assert!(!report.needs_login);
    assert!(report.external_files.is_empty());
}

#[test]
fn recognizes_wireguard() {
    let report = inspect(wg().as_bytes()).unwrap();
    assert_eq!(report.kind, Kind::WireGuard);
    assert!(!report.needs_login);
}

#[test]
fn accepts_windows_line_endings_and_bom() {
    let ovpn = format!("\u{feff}{}", OVPN.replace('\n', "\r\n"));
    assert_eq!(inspect(ovpn.as_bytes()).unwrap().kind, Kind::OpenVpn);
    let wg = format!("\u{feff}{}", wg().replace('\n', "\r\n"));
    assert_eq!(inspect(wg.as_bytes()).unwrap().kind, Kind::WireGuard);
}

#[test]
fn finds_remote_inside_connection_block() {
    let config = "client\ndev tun\n<connection>\nremote vpn.example.com 1194\n</connection>\n";
    assert_eq!(inspect(config.as_bytes()).unwrap().kind, Kind::OpenVpn);
}

#[test]
fn login_needed_for_auth_user_pass() {
    assert!(inspect(&ovpn_with("auth-user-pass")).unwrap().needs_login);
    assert!(
        inspect(&ovpn_with("auth-user-pass # ask me"))
            .unwrap()
            .needs_login
    );
}

#[test]
fn commented_out_options_are_ignored() {
    let report = inspect(&ovpn_with("# auth-user-pass\n; up /tmp/x.sh")).unwrap();
    assert!(!report.needs_login);
}

#[test]
fn lists_external_files_once() {
    let report = inspect(&ovpn_with("cert me.crt\nkey me.key\nkey me.key")).unwrap();
    assert_eq!(report.external_files, ["cert", "key"]);
}

#[test]
fn inline_marker_is_not_an_external_file() {
    let report = inspect(&ovpn_with("ca [inline]")).unwrap();
    assert!(report.external_files.is_empty());
}

#[test]
fn certificate_text_is_not_read_as_options() {
    let config = OVPN.replace("FAKE", "up /tmp/x.sh");
    assert!(inspect(config.as_bytes()).is_ok());
}

#[test]
fn blocks_openvpn_options_that_run_code() {
    for option in [
        "up",
        "down",
        "route-up",
        "route-pre-down",
        "ipchange",
        "tls-verify",
        "plugin",
        "iproute",
        "engine",
        "providers",
        "pkcs11-providers",
        "config",
    ] {
        assert_eq!(
            inspect(&ovpn_with(&format!("{option} /tmp/x"))),
            Err(Problem::Blocked(option)),
            "{option}"
        );
    }
}

#[test]
fn blocked_option_cannot_hide_behind_openvpn_syntax() {
    for line in [
        "--up /tmp/x",
        "\"up\" /tmp/x",
        "'up' /tmp/x",
        "\\u\\p /tmp/x",
        "\t up\t/tmp/x",
    ] {
        assert_eq!(
            inspect(&ovpn_with(line)),
            Err(Problem::Blocked("up")),
            "{line}"
        );
    }
}

#[test]
fn blocked_option_cannot_hide_in_connection_block() {
    let config = ovpn_with("<connection>\nremote a.example.com\nup /tmp/x\n</connection>");
    assert_eq!(inspect(&config), Err(Problem::Blocked("up")));
}

#[test]
fn blocks_wireguard_hooks_in_any_case() {
    for (line, name) in [
        ("PreUp = x", "PreUp"),
        ("postup=x", "PostUp"),
        ("PREDOWN = x", "PreDown"),
        ("PostDown = x", "PostDown"),
    ] {
        assert_eq!(
            inspect(&wg_with(line)),
            Err(Problem::Blocked(name)),
            "{line}"
        );
    }
}

#[test]
fn wireguard_hook_in_comment_is_ignored() {
    assert!(inspect(&wg_with("# PostUp = x")).is_ok());
}

#[test]
fn reports_what_is_missing() {
    assert_eq!(
        inspect(b"client\ndev tun\n"),
        Err(Problem::Missing("remote"))
    );
    let key = key();
    for (config, name) in [
        (
            "[Interface]\nAddress = 10.0.0.2/32\n".to_owned(),
            "PrivateKey",
        ),
        (format!("[Interface]\nPrivateKey = {key}\n"), "Address"),
        (
            format!("[Interface]\nPrivateKey = {key}\nAddress = 10.0.0.2\n"),
            "Peer",
        ),
        (
            format!("[Interface]\nPrivateKey = {key}\nAddress = 10.0.0.2\n[Peer]\n"),
            "PublicKey",
        ),
    ] {
        assert_eq!(inspect(config.as_bytes()), Err(Problem::Missing(name)));
    }
}

#[test]
fn rejects_broken_openvpn_syntax() {
    assert_eq!(
        inspect(&ovpn_with("<key>\nFAKE")),
        Err(Problem::UnclosedBlock)
    );
    assert_eq!(
        inspect(&ovpn_with("setenv A \"x")),
        Err(Problem::UnclosedQuote)
    );
}

#[test]
fn rejects_input_that_is_not_a_config() {
    assert_eq!(inspect(b" \n\n"), Err(Problem::Empty));
    assert_eq!(inspect(b"hello"), Err(Problem::Unrecognized));
    assert_eq!(inspect(&[0xff, 0xfe, 0x00]), Err(Problem::NotText));
    assert_eq!(inspect(b"client\0"), Err(Problem::NotText));
    assert_eq!(
        inspect(&vec![b'a'; 1024 * 1024 + 1]),
        Err(Problem::TooLarge)
    );
}

#[test]
fn rejects_malformed_wireguard_values() {
    for (from, to, name) in [
        (key(), "short".to_owned(), "PrivateKey"),
        ("10.0.0.2/32".into(), "10.0.0.2/33".into(), "Address"),
        (
            "10.0.0.2/32".into(),
            "10.0.0.2/32\nset ipv4.dns 1.1.1.1".into(),
            "Interface",
        ),
        ("0.0.0.0/0".into(), "everything".into(), "AllowedIPs"),
        (
            "vpn.example.com:51820".into(),
            "vpn.example.com".into(),
            "Endpoint",
        ),
        (
            "vpn.example.com:51820".into(),
            "a b:51820".into(),
            "Endpoint",
        ),
        (
            "vpn.example.com:51820".into(),
            "a,b:51820".into(),
            "Endpoint",
        ),
    ] {
        let config = wg().replacen(&from, &to, 1);
        assert_eq!(
            inspect(config.as_bytes()),
            Err(Problem::Invalid(name)),
            "{to}"
        );
    }
}

#[test]
fn refuses_wireguard_routing_it_cannot_keep() {
    assert_eq!(
        inspect(&wg_with("Table = off")),
        Err(Problem::Unsupported("Table"))
    );
    assert_eq!(
        inspect(&wg_with("FwMark = 1")),
        Err(Problem::Unsupported("FwMark"))
    );
    assert!(inspect(&wg_with("Table = auto")).is_ok());
}

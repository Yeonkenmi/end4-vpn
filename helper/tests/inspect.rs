use end4_vpn_helper::{Kind, Problem, inspect};

const OVPN: &str = "client\ndev tun\nremote vpn.example.com 1194 udp\n<ca>\nFAKE\n</ca>\n";
const WG: &str = "[Interface]\nPrivateKey = FAKE\nAddress = 10.0.0.2/32\n\n[Peer]\nPublicKey = FAKE\nEndpoint = vpn.example.com:51820\nAllowedIPs = 0.0.0.0/0\n";

fn ovpn_with(line: &str) -> Vec<u8> {
    format!("{OVPN}{line}\n").into_bytes()
}

fn wg_with(line: &str) -> Vec<u8> {
    WG.replace("[Peer]", &format!("{line}\n[Peer]"))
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
    let report = inspect(WG.as_bytes()).unwrap();
    assert_eq!(report.kind, Kind::WireGuard);
    assert!(!report.needs_login);
}

#[test]
fn accepts_windows_line_endings_and_bom() {
    let ovpn = format!("\u{feff}{}", OVPN.replace('\n', "\r\n"));
    assert_eq!(inspect(ovpn.as_bytes()).unwrap().kind, Kind::OpenVpn);
    let wg = format!("\u{feff}{}", WG.replace('\n', "\r\n"));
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
    assert_eq!(
        inspect(b"[Interface]\nAddress = 10.0.0.2/32\n"),
        Err(Problem::Missing("PrivateKey"))
    );
    assert_eq!(
        inspect(b"[Interface]\nPrivateKey = FAKE\n"),
        Err(Problem::Missing("Peer"))
    );
    assert_eq!(
        inspect(b"[Interface]\nPrivateKey = FAKE\n[Peer]\n"),
        Err(Problem::Missing("PublicKey"))
    );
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

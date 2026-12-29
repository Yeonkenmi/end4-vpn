//! The largest accepted config must still feel instant in the dialog.

use std::time::{Duration, Instant};

use end4_vpn_helper::{MAX_SIZE, inspect};

fn fill(start: &str, line: &str) -> Vec<u8> {
    let mut config = start.as_bytes().to_vec();
    while config.len() + line.len() <= MAX_SIZE {
        config.extend_from_slice(line.as_bytes());
    }
    config
}

#[test]
fn largest_configs_finish_quickly() {
    let ovpn = "client\nremote a.example.com\n";
    let key = "A".repeat(43) + "=";
    let interface = format!("[Interface]\nPrivateKey = {key}\nAddress = 10.0.0.2\n");
    let peer = format!("[Peer]\nPublicKey = {key}\n");
    let cases = [
        ("options", fill(ovpn, "verb 3\n")),
        ("blocks", fill(ovpn, "<ca>\n</ca>\n")),
        ("files", fill(ovpn, "ca a\ncert b\nkey c\n")),
        ("one long line", fill(ovpn, "a")),
        ("peers", fill(&interface, &peer)),
    ];
    for (name, config) in cases {
        let start = Instant::now();
        assert!(inspect(&config).is_ok(), "{name}");
        // Generous on purpose: this catches quadratic slowdowns, not a busy computer.
        assert!(
            start.elapsed() < Duration::from_secs(1),
            "{name} took {:?}",
            start.elapsed()
        );
    }
}

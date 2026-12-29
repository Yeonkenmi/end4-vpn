//! Hostile input: nothing may crash the inspector or slip a blocked option past it.

use end4_vpn_helper::{Problem, inspect};

const OVPN: &str = "client\ndev tun\nremote vpn.example.com 1194 udp\n<ca>\nFAKE\n</ca>\nverb 3\n";

fn wg() -> String {
    let key = "A".repeat(43) + "=";
    format!(
        "[Interface]
PrivateKey = {key}
Address = 10.0.0.2/32

[Peer]
PublicKey = {key}
"
    )
}

/// Small fixed-seed generator, so a failure can be repeated.
struct Random(u64);

impl Random {
    fn below(&mut self, limit: usize) -> usize {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0 % limit as u64) as usize
    }
}

#[test]
fn damaged_configs_never_crash() {
    let mut random = Random(0x5eed);
    let wireguard = wg();
    assert!(inspect(wireguard.as_bytes()).is_ok());
    let special = b"<>/[]\"'\\#;-=\n\r\t \0\xff";
    for round in 0..50_000 {
        let mut bytes = if round % 2 == 0 {
            OVPN
        } else {
            wireguard.as_str()
        }
        .as_bytes()
        .to_vec();
        for _ in 0..=random.below(8) {
            let at = random.below(bytes.len());
            match random.below(3) {
                0 => bytes[at] = special[random.below(special.len())],
                1 => bytes.insert(at, special[random.below(special.len())]),
                _ => bytes.truncate(at.max(1)),
            }
        }
        let _ = inspect(&bytes);
    }
}

#[test]
fn blocked_option_is_caught_on_every_line_outside_a_block() {
    let lines: Vec<&str> = OVPN.lines().collect();
    for at in [0, 1, 2, 3, 6, 7] {
        let mut config = lines.clone();
        config.insert(at, "up /tmp/x");
        let config = config.join("\n");
        assert_eq!(
            inspect(config.as_bytes()),
            Err(Problem::Blocked("up")),
            "line {at}"
        );
    }
}

#[test]
fn fake_block_end_does_not_hide_a_blocked_option() {
    let config = "client\nremote a.example.com\n<ca>\nx\n  </ca>\nup /tmp/x\n<ca>\nx\n</ca>\n";
    assert_eq!(inspect(config.as_bytes()), Err(Problem::Blocked("up")));
}

#[test]
fn blocked_option_as_a_block_is_caught() {
    let config = format!("{OVPN}<up>\n/tmp/x\n</up>\n");
    assert_eq!(inspect(config.as_bytes()), Err(Problem::Blocked("up")));
}

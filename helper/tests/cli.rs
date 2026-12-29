use std::io::Write;
use std::process::{Command, Stdio};

fn run(args: &[&str], input: &[u8]) -> (Option<i32>, String) {
    let mut child = Command::new(env!("CARGO_BIN_EXE_end4-vpn-helper"))
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    // The helper may exit before reading everything; that is not a test failure.
    let _ = child.stdin.take().unwrap().write_all(input);
    let output = child.wait_with_output().unwrap();
    (
        output.status.code(),
        String::from_utf8(output.stdout).unwrap(),
    )
}

#[test]
fn prints_report_as_json() {
    let config = b"client\nremote vpn.example.com\nauth-user-pass\nca ca.crt\n";
    let (code, out) = run(&["inspect"], config);
    assert_eq!(code, Some(0));
    assert_eq!(
        out,
        "{\"ok\":true,\"type\":\"openvpn\",\"needs_login\":true,\"external_files\":[\"ca\"]}\n"
    );
}

#[test]
fn prints_problem_as_json() {
    let (code, out) = run(&["inspect"], b"client\nremote vpn.example.com\nup /tmp/x\n");
    assert_eq!(code, Some(1));
    assert_eq!(
        out,
        "{\"ok\":false,\"error\":\"blocked\",\"detail\":\"up\"}\n"
    );
}

#[test]
fn oversized_input_is_refused() {
    let (code, out) = run(&["inspect"], &vec![b'a'; 3 * 1024 * 1024]);
    assert_eq!(code, Some(1));
    assert_eq!(
        out,
        "{\"ok\":false,\"error\":\"too_large\",\"detail\":\"\"}\n"
    );
}

#[test]
fn unknown_command_is_a_usage_error() {
    let (code, out) = run(&["nope"], b"");
    assert_eq!(code, Some(2));
    assert_eq!(out, "");
}

#[test]
fn secrets_never_reach_the_output() {
    for config in [
        "[Interface]\nPrivateKey = TOPSECRET\n[Peer]\nPublicKey = X\n",
        "[Interface]\nPrivateKey = TOPSECRET\nPostUp = TOPSECRET\n",
        "client\nremote a.example.com\n<key>\nTOPSECRET\n</key>\n",
        "client\nremote a.example.com\n<key>\nTOPSECRET\n",
        "TOPSECRET\n",
    ] {
        let mut child = Command::new(env!("CARGO_BIN_EXE_end4-vpn-helper"))
            .arg("inspect")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        child
            .stdin
            .take()
            .unwrap()
            .write_all(config.as_bytes())
            .unwrap();
        let output = child.wait_with_output().unwrap();
        for stream in [output.stdout, output.stderr] {
            assert!(
                !String::from_utf8(stream).unwrap().contains("TOPSECRET"),
                "{config}"
            );
        }
    }
}

#[test]
fn many_helpers_can_run_at_once() {
    let workers: Vec<_> = (0..50)
        .map(|_| std::thread::spawn(|| run(&["inspect"], b"client\nremote a.example.com\n").0))
        .collect();
    for worker in workers {
        assert_eq!(worker.join().unwrap(), Some(0));
    }
}

#[test]
fn non_english_text_and_utf16_files() {
    let (code, _) = run(
        &["inspect"],
        "# peladen kantor – 東京\nclient\nremote a.example.com\n".as_bytes(),
    );
    assert_eq!(code, Some(0));

    let utf16: Vec<u8> = "client\nremote a.example.com\n"
        .encode_utf16()
        .flat_map(u16::to_le_bytes)
        .collect();
    let (code, out) = run(&["inspect"], &utf16);
    assert_eq!(code, Some(1));
    assert!(out.contains("not_text"));
}

#[test]
fn bad_names_are_refused_before_anything_is_saved() {
    let config = b"client\nremote a.example.com\n";
    for name in ["", "   ", "two\nlines", &"x".repeat(65)] {
        let (code, out) = run(&["import", name], config);
        assert_eq!(code, Some(1), "{name:?}");
        assert!(out.contains("bad_name"), "{out}");
    }
}

#[test]
fn remove_only_accepts_a_uuid() {
    let (code, out) = run(&["remove", "--help"], b"");
    assert_eq!(code, Some(1));
    assert!(out.contains("no_such_profile"), "{out}");
}

#[test]
fn profile_commands_only_accept_a_uuid() {
    for args in [["connect", "--help"], ["disconnect", "HTB"]] {
        let (code, out) = run(&args, b"");
        assert_eq!(code, Some(1));
        assert!(out.contains("no_such_profile"), "{out}");
    }
    for args in [&["config", "../x"][..], &["edit", "../x", "name"]] {
        let (code, out) = run(args, b"");
        assert_eq!(code, Some(1));
        assert!(out.contains("no_such_profile"), "{out}");
    }
}

#[test]
fn login_needs_both_lines() {
    for input in [
        "",
        "user",
        "\npass\nclient\nremote a\n",
        "user\n\nclient\nremote a\n",
        "us\ter\npass\nclient\nremote a\n",
    ] {
        let (code, out) = run(&["import", "--login", "x"], input.as_bytes());
        assert_eq!(code, Some(1), "{input:?}");
        assert!(out.contains("bad_login"), "{out}");
    }
}

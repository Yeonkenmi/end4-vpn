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

use std::io::{self, Read};
use std::process::ExitCode;

use end4_vpn_helper::{Kind, MAX_SIZE, Problem, Report, inspect};

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args != ["inspect"] {
        eprintln!("usage: end4-vpn-helper inspect < config");
        return ExitCode::from(2);
    }

    let mut input = Vec::new();
    // One byte over the limit is enough to tell that the input is too large.
    if let Err(error) = io::stdin()
        .take(MAX_SIZE as u64 + 1)
        .read_to_end(&mut input)
    {
        eprintln!("could not read the config: {error}");
        return ExitCode::from(2);
    }

    match inspect(&input) {
        Ok(report) => {
            println!("{}", report_json(&report));
            ExitCode::SUCCESS
        }
        Err(problem) => {
            println!("{}", problem_json(&problem));
            ExitCode::FAILURE
        }
    }
}

// Every string printed below is a constant from this program, never text from the config,
// so nothing needs escaping and no key can leak into the output.

fn report_json(report: &Report) -> String {
    let kind = match report.kind {
        Kind::OpenVpn => "openvpn",
        Kind::WireGuard => "wireguard",
    };
    let files: Vec<String> = report
        .external_files
        .iter()
        .map(|name| format!("\"{name}\""))
        .collect();
    format!(
        "{{\"ok\":true,\"type\":\"{kind}\",\"needs_login\":{},\"external_files\":[{}]}}",
        report.needs_login,
        files.join(",")
    )
}

fn problem_json(problem: &Problem) -> String {
    let (error, detail) = match problem {
        Problem::Empty => ("empty", ""),
        Problem::TooLarge => ("too_large", ""),
        Problem::NotText => ("not_text", ""),
        Problem::Unrecognized => ("unrecognized", ""),
        Problem::Blocked(option) => ("blocked", *option),
        Problem::Missing(name) => ("missing", *name),
        Problem::UnclosedBlock => ("unclosed_block", ""),
        Problem::UnclosedQuote => ("unclosed_quote", ""),
    };
    format!("{{\"ok\":false,\"error\":\"{error}\",\"detail\":\"{detail}\"}}")
}

use std::io::{self, Read};
use std::process::ExitCode;

use end4_vpn_helper::network_manager::{self, Saved};
use end4_vpn_helper::{Kind, MAX_SIZE, Problem, Report, inspect};

const USAGE: &str = "usage: end4-vpn-helper inspect < config
       end4-vpn-helper import [--all-traffic] NAME < config
       end4-vpn-helper remove UUID";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();

    let result = match args.as_slice() {
        ["inspect"] => read_config().map(|input| inspect(&input).map(|r| report_json(&r))),
        ["import", "--all-traffic", name] => read_config().map(|input| import(&input, name, true)),
        ["import", name] if !name.starts_with("--") => {
            read_config().map(|input| import(&input, name, false))
        }
        ["remove", uuid] => Ok(network_manager::remove(uuid).map(|()| "{\"ok\":true}".to_owned())),
        _ => {
            eprintln!("{USAGE}");
            return ExitCode::from(2);
        }
    };

    match result {
        Ok(Ok(json)) => {
            println!("{json}");
            ExitCode::SUCCESS
        }
        Ok(Err(problem)) => {
            println!("{}", problem_json(&problem));
            ExitCode::FAILURE
        }
        Err(error) => {
            eprintln!("could not read the config: {error}");
            ExitCode::from(2)
        }
    }
}

fn read_config() -> io::Result<Vec<u8>> {
    let mut input = Vec::new();
    // One byte over the limit is enough to tell that the input is too large.
    io::stdin()
        .take(MAX_SIZE as u64 + 1)
        .read_to_end(&mut input)?;
    Ok(input)
}

fn import(input: &[u8], name: &str, all_traffic: bool) -> Result<String, Problem> {
    let Saved { uuid, needs_login } = network_manager::import(input, name, all_traffic)?;
    Ok(format!(
        "{{\"ok\":true,\"uuid\":\"{uuid}\",\"needs_login\":{needs_login}}}"
    ))
}

// Every string printed below is a constant from this program or a checked UUID, never text from
// the config, so nothing needs escaping and no key can leak into the output.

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
        Problem::Invalid(name) => ("invalid", *name),
        Problem::Unsupported(name) => ("unsupported", *name),
        Problem::UnclosedBlock => ("unclosed_block", ""),
        Problem::UnclosedQuote => ("unclosed_quote", ""),
        Problem::BadName => ("bad_name", ""),
        Problem::NeedsFile(option) => ("needs_file", *option),
        Problem::NoNetworkManager => ("no_network_manager", ""),
        Problem::NoOpenVpnPlugin => ("no_openvpn_plugin", ""),
        Problem::NoSuchProfile => ("no_such_profile", ""),
        Problem::SaveFailed => ("save_failed", ""),
        Problem::RemoveFailed => ("remove_failed", ""),
    };
    format!("{{\"ok\":false,\"error\":\"{error}\",\"detail\":\"{detail}\"}}")
}

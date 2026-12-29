use std::io::{self, Read};
use std::process::ExitCode;

use end4_vpn_helper::configs;
use end4_vpn_helper::network_manager::{self, Login, Saved};
use end4_vpn_helper::profiles::{self, Profile, State};
use end4_vpn_helper::{Kind, MAX_SIZE, Problem, Report, inspect};

const USAGE: &str = "usage: end4-vpn-helper inspect < config
       end4-vpn-helper import [--all-traffic] [--login] NAME < config
           --login: the first two lines are the username and password
       end4-vpn-helper list
       end4-vpn-helper connect UUID
       end4-vpn-helper disconnect UUID
       end4-vpn-helper config UUID
           prints the config, or one rebuilt from the profile, private keys included
       end4-vpn-helper edit [--all-traffic] [--login] UUID NAME < config
           an empty config keeps the old one
       end4-vpn-helper remove UUID";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();

    let result = match args.as_slice() {
        ["inspect"] => read_config().map(|input| inspect(&input).map(|r| report_json(&r))),
        ["import", options @ .., name]
            if !name.starts_with("--")
                && options
                    .iter()
                    .all(|o| ["--all-traffic", "--login"].contains(o)) =>
        {
            let has = |option| options.contains(&option);
            read_config().map(|input| import(&input, name, has("--all-traffic"), has("--login")))
        }
        ["list"] => Ok(profiles::list().map(|list| list_json(&list))),
        ["connect", uuid] => Ok(done(profiles::connect(uuid))),
        ["disconnect", uuid] => Ok(done(profiles::disconnect(uuid))),
        ["config", uuid] => Ok(configs::read(uuid)
            .map(|config| format!("{{\"ok\":true,\"config\":{}}}", json_string(&config)))),
        ["edit", options @ .., uuid, name]
            if options
                .iter()
                .all(|o| ["--all-traffic", "--login"].contains(o)) =>
        {
            let has = |option| options.contains(&option);
            read_config().map(|input| {
                let (login, config) = split_login(&input, has("--login"))?;
                network_manager::edit(uuid, config, name, has("--all-traffic"), login.as_ref())
                    .map(|uuid| format!("{{\"ok\":true,\"uuid\":\"{uuid}\"}}"))
            })
        }
        ["remove", uuid] => Ok(done(network_manager::remove(uuid))),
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

fn import(input: &[u8], name: &str, all_traffic: bool, login: bool) -> Result<String, Problem> {
    let (login, config) = split_login(input, login)?;
    let Saved { uuid, needs_login } =
        network_manager::import(config, name, all_traffic, login.as_ref())?;
    Ok(format!(
        "{{\"ok\":true,\"uuid\":\"{uuid}\",\"needs_login\":{needs_login}}}"
    ))
}

fn split_login(input: &[u8], login: bool) -> Result<(Option<Login<'_>>, &[u8]), Problem> {
    if !login {
        return Ok((None, input));
    }
    let (login, config) = Login::read(input)?;
    Ok((Some(login), config))
}

fn done(result: Result<(), Problem>) -> Result<String, Problem> {
    result.map(|()| "{\"ok\":true}".to_owned())
}

// Apart from profile names and the answer to `config`, every string printed below is a constant from this program or a
// checked value, never text from the config, so no key can leak into the output.

fn list_json(list: &[Profile]) -> String {
    let profiles: Vec<String> = list
        .iter()
        .map(|p| {
            let state = match p.state {
                State::Off => "off",
                State::Connecting => "connecting",
                State::On => "on",
            };
            format!(
                "{{\"id\":\"{}\",\"name\":{},\"type\":\"{}\",\"state\":\"{state}\",\"address\":{},\"split_only\":{},\"last_used\":{}}}",
                p.uuid, json_string(&p.name), p.kind, json_string(&p.address), p.split_only, p.last_used
            )
        })
        .collect();
    format!(
        "{{\"ok\":true,\"manual\":{},\"profiles\":[{}]}}",
        profiles::manual_openvpn(),
        profiles.join(",")
    )
}

fn json_string(text: &str) -> String {
    let mut out = String::from("\"");
    for c in text.chars() {
        match c {
            '"' | '\\' => out.extend(['\\', c]),
            c if c.is_control() => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out + "\""
}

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
        Problem::BadLogin => ("bad_login", ""),
        Problem::NeedsFile(option) => ("needs_file", *option),
        Problem::NoNetworkManager => ("no_network_manager", ""),
        Problem::NoOpenVpnPlugin => ("no_openvpn_plugin", ""),
        Problem::NoSuchProfile => ("no_such_profile", ""),
        Problem::SaveFailed => ("save_failed", ""),
        Problem::StillOn => ("still_on", ""),
        Problem::RemoveFailed => ("remove_failed", ""),
        Problem::Offline => ("offline", ""),
        Problem::LoginFailed => ("login_failed", ""),
        Problem::Unreachable => ("unreachable", ""),
        Problem::ConnectFailed => ("connect_failed", ""),
        Problem::DisconnectFailed => ("disconnect_failed", ""),
    };
    format!("{{\"ok\":false,\"error\":\"{error}\",\"detail\":\"{detail}\"}}")
}

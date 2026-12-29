use crate::{Kind, Problem, Report};

/// Options that run a program, load a library, or pull in another config.
const BLOCKED: [&str; 18] = [
    "up",
    "down",
    "route-up",
    "route-pre-down",
    "ipchange",
    "tls-verify",
    "tls-crypt-v2-verify",
    "auth-user-pass-verify",
    "client-connect",
    "client-disconnect",
    "client-crresponse",
    "learn-address",
    "plugin",
    "iproute",
    "engine",
    "providers",
    "pkcs11-providers",
    "config",
];

const FILE_OPTIONS: [&str; 10] = [
    "ca",
    "cert",
    "key",
    "extra-certs",
    "pkcs12",
    "tls-auth",
    "tls-crypt",
    "tls-crypt-v2",
    "crl-verify",
    "secret",
];

/// Any of these means the text was meant to be an OpenVPN config.
const TYPICAL: [&str; 5] = ["client", "tls-client", "remote", "dev", "proto"];

pub fn inspect(text: &str) -> Result<Report, Problem> {
    let mut report = Report {
        kind: Kind::OpenVpn,
        needs_login: false,
        external_files: Vec::new(),
    };
    let (mut typical, mut remote) = (false, false);
    let mut in_connection = false;
    let mut lines = text.lines();

    while let Some(line) = lines.next() {
        let words = split_words(line)?;
        let Some(first) = words.first() else { continue };

        match first.as_str() {
            "<connection>" => {
                in_connection = true;
                continue;
            }
            "</connection>" => {
                in_connection = false;
                continue;
            }
            _ => {}
        }

        let block = first
            .strip_prefix('<')
            .and_then(|rest| rest.strip_suffix('>'));
        if let Some(tag) = block {
            let end = format!("</{tag}>");
            if !lines.any(|line| line.trim_start().starts_with(&end)) {
                return Err(Problem::UnclosedBlock);
            }
        }

        let option = block.unwrap_or_else(|| first.strip_prefix("--").unwrap_or(first));
        if let Some(blocked) = BLOCKED.into_iter().find(|name| *name == option) {
            return Err(Problem::Blocked(blocked));
        }
        typical |= TYPICAL.contains(&option);
        remote |= option == "remote";
        report.needs_login |= option == "auth-user-pass";

        let has_path = block.is_none() && words.get(1).is_some_and(|value| value != "[inline]");
        if let Some(name) = FILE_OPTIONS.into_iter().find(|name| *name == option)
            && has_path
            && !report.external_files.contains(&name)
        {
            report.external_files.push(name);
        }
    }

    if in_connection {
        return Err(Problem::UnclosedBlock);
    }
    if !typical {
        return Err(Problem::Unrecognized);
    }
    if !remote {
        return Err(Problem::Missing("remote"));
    }
    Ok(report)
}

/// Splits a line the way OpenVPN does, so quoting or escaping cannot disguise an option.
fn split_words(line: &str) -> Result<Vec<String>, Problem> {
    let mut words = Vec::new();
    let mut chars = line.chars().peekable();

    loop {
        while chars.next_if(|c| is_space(*c)).is_some() {}
        match chars.peek() {
            None | Some('#' | ';') => return Ok(words),
            Some(_) => {}
        }

        let mut word = String::new();
        let mut quote = None;
        while let Some(c) = chars.next() {
            match quote {
                Some(q) if c == q => quote = None,
                None if c == '"' || c == '\'' => quote = Some(c),
                None if is_space(c) => break,
                _ if c == '\\' && quote != Some('\'') => word.extend(chars.next()),
                _ => word.push(c),
            }
        }
        if quote.is_some() {
            return Err(Problem::UnclosedQuote);
        }
        words.push(word);
    }
}

fn is_space(c: char) -> bool {
    c.is_ascii_whitespace() || c == '\u{b}'
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn splits_words_like_openvpn() {
        let cases: [(&str, &[&str]); 9] = [
            ("", &[]),
            ("   ", &[]),
            ("remote a 1194", &["remote", "a", "1194"]),
            ("setenv NAME 'two words'", &["setenv", "NAME", "two words"]),
            (r#"setenv NAME "a\"b""#, &["setenv", "NAME", "a\"b"]),
            (r"setenv NAME 'a\b'", &["setenv", "NAME", r"a\b"]),
            ("dev tun # note", &["dev", "tun"]),
            ("dev tun ; note", &["dev", "tun"]),
            ("password a#b", &["password", "a#b"]),
        ];
        for (line, want) in cases {
            assert_eq!(split_words(line).unwrap(), want, "{line}");
        }
    }

    #[test]
    fn unfinished_quote_is_an_error() {
        assert_eq!(split_words("a 'b"), Err(Problem::UnclosedQuote));
        assert_eq!(split_words("a \"b"), Err(Problem::UnclosedQuote));
    }
}

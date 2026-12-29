use crate::{Kind, Problem, Report};

/// wg-quick runs these as root shell commands.
const HOOKS: [&str; 4] = ["PreUp", "PostUp", "PreDown", "PostDown"];

fn meaningful_lines(text: &str) -> impl Iterator<Item = &str> {
    text.lines()
        .map(|line| line.split('#').next().unwrap_or("").trim())
        .filter(|line| !line.is_empty())
}

pub fn looks_like(text: &str) -> bool {
    meaningful_lines(text).next().is_some_and(|line| {
        line.eq_ignore_ascii_case("[interface]") || line.eq_ignore_ascii_case("[peer]")
    })
}

pub fn inspect(text: &str) -> Result<Report, Problem> {
    let (mut private_key, mut peer, mut public_key) = (false, false, false);

    for line in meaningful_lines(text) {
        if line.eq_ignore_ascii_case("[peer]") {
            peer = true;
            continue;
        }
        let key = line.split('=').next().unwrap_or("").trim();
        if let Some(hook) = HOOKS
            .into_iter()
            .find(|hook| key.eq_ignore_ascii_case(hook))
        {
            return Err(Problem::Blocked(hook));
        }
        private_key |= key.eq_ignore_ascii_case("PrivateKey");
        public_key |= key.eq_ignore_ascii_case("PublicKey");
    }

    for (found, name) in [
        (private_key, "PrivateKey"),
        (peer, "Peer"),
        (public_key, "PublicKey"),
    ] {
        if !found {
            return Err(Problem::Missing(name));
        }
    }
    Ok(Report {
        kind: Kind::WireGuard,
        needs_login: false,
        external_files: Vec::new(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn looks_like_checks_only_the_first_real_line() {
        assert!(looks_like("# my server\n\n [Interface] \n"));
        assert!(looks_like("[PEER]\n"));
        assert!(!looks_like("client\n[Interface]\n"));
        assert!(!looks_like("# [Interface]\n"));
    }
}

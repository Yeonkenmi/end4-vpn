//! Keeps the text of each imported config, so it can be edited later. NetworkManager can't give it
//! back: its export drops options, and WireGuard has none.
//!
//! The text holds private keys, so only this user can open the files.

use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::PathBuf;

use crate::Problem;
use crate::network_manager::{data_home, is_uuid};

fn path(uuid: &str) -> Option<PathBuf> {
    // The name becomes part of a path
    is_uuid(uuid).then(|| Some(data_home()?.join("end4-vpn/configs").join(uuid)))?
}

pub(crate) fn save(uuid: &str, config: &[u8]) -> io::Result<()> {
    let path = path(uuid).ok_or(io::ErrorKind::NotFound)?;
    if let Some(folder) = path.parent() {
        DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(folder)?;
    }
    OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)?
        .write_all(config)
}

/// The config as it was imported. Empty for a profile that was not made by `import`.
pub fn read(uuid: &str) -> Result<String, Problem> {
    let path = path(uuid).ok_or(Problem::NoSuchProfile)?;
    Ok(fs::read_to_string(path).unwrap_or_default())
}

pub(crate) fn delete(uuid: &str) -> io::Result<()> {
    let path = path(uuid).ok_or(io::ErrorKind::NotFound)?;
    match fs::remove_file(path) {
        Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error),
        _ => Ok(()),
    }
}

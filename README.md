# end4-vpn

A VPN tile and dialog for the right sidebar of [end-4's Hyprland dots](https://github.com/end-4/dots-hyprland) (illogical-impulse). Paste an OpenVPN or WireGuard config, switch it on, switch it off. It uses the sidebar's own widgets and colors, so it follows your theme.

![VPN tile and dialog in the dark theme](prototype/shots/overview-dark.png)

> **Not installable yet.** The dialog, the service, and the helper work and are tested, but the installer that adds them to the sidebar is still being written. See [Install](#install) for what you can already try.

## What it does

- Adds a VPN from a pasted config or a `.ovpn` / `.conf` file, and asks for a username and password only if the config needs them.
- Keeps one VPN on at a time. Switching to another turns off the first.
- Never connects by itself, not even after a reboot.
- Sends only the VPN's own network through OpenVPN by default. A switch in the dialog changes that. WireGuard follows `AllowedIPs`.
- Shows VPNs you connect or disconnect in a terminal through NetworkManager. An `openvpn` you started by hand is left alone, and the dialog tells you it is running.

## Requirements

- Arch Linux with end-4's dots (illogical-impulse, Quickshell version)
- NetworkManager
- `networkmanager-openvpn`, for OpenVPN configs
- `kdialog`, for the file picker
- `rust`, to build the helper

```bash
sudo pacman -S --needed networkmanager networkmanager-openvpn kdialog rust
```

## Install

The installer is not in this repository yet. Until then you can look at the dialog, and use the helper from a terminal.

Open the dialog in its own window, with fake data. It runs in a temporary copy of your shell and changes nothing:

```bash
git clone https://github.com/Yeonkenmi/end4-vpn.git
cd end4-vpn
prototype/run.sh
```

Build the helper and add a real VPN:

```bash
cargo build --release --manifest-path helper/Cargo.toml
helper/target/release/end4-vpn-helper import my-vpn < my-vpn.ovpn
nmcli connection up my-vpn
```

Remove it again, with the `uuid` that `import` printed:

```bash
helper/target/release/end4-vpn-helper remove UUID
```

## How it works

The sidebar never talks to the network itself. It asks a small Rust program, `end4-vpn-helper`, which checks the config and passes it to NetworkManager through `nmcli`.

![The sidebar's tile and dialog use the Vpn.qml service. It calls end4-vpn-helper, which makes every change through nmcli in NetworkManager. nmcli monitor reports changes back to the service.](docs/architecture.jpeg)

`Vpn.qml` waits for change events instead of checking on a timer, so it does next to nothing while the network is quiet.

## Safety

A VPN config can run programs on your computer. The helper refuses OpenVPN options such as `up`, `down`, and `plugin`, and the WireGuard hooks `PreUp`, `PostUp`, `PreDown`, and `PostDown`.

Keys and passwords go to the helper and to `nmcli` over stdin or through a temporary file only you can read, never as command arguments. They are not logged, and error messages name the option that is wrong, not its value. NetworkManager then stores them the way it stores Wi-Fi passwords. Certificates and keys from an OpenVPN config go to `~/.local/share/networkmanagement/certificates/nm-openvpn/`, and are deleted together with the profile.

## Limits

- An OpenVPN config has to include its certificates. One that points to separate files is refused.
- WireGuard's `FwMark`, and any `Table` other than `auto`, are refused because NetworkManager would treat them differently.
- Tested on one computer so far.

## Development

```
src/          sidebar files: the service and the dialog
helper/       the Rust program
prototype/    the dialog in its own window, and the UI tests
docs/         the diagram above
```

Run every check:

```bash
./test.sh
```

It needs `xvfb-run` (from `xorg-server-xvfb`). The tests start their own NetworkManager in a sandbox without root, so your real connections are not touched. To run them before each push:

```bash
git config core.hooksPath .githooks
```

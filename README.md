# end4-vpn

A VPN tile and dialog for the right sidebar of [end-4's Hyprland dots](https://github.com/end-4/dots-hyprland) (illogical-impulse). Paste an OpenVPN or WireGuard config, switch it on, switch it off. It uses the sidebar's own widgets and colors, so it follows your theme.

![VPN tile and dialog in the dark theme](prototype/shots/overview-dark.png)

## What it does

- Adds a VPN from a pasted config or a `.ovpn` / `.conf` file, and asks for a username and password only if the config needs them.
- Edits a VPN's name and config, or deletes it: click or right-click it in the dialog. It has to be off first.
- Keeps one VPN on at a time. Switching to another turns off the first.
- Never connects by itself, not even after a reboot.
- Sends only the VPN's own network through OpenVPN by default. A switch under Edit changes that. WireGuard follows `AllowedIPs`.
- Shows VPNs you connect or disconnect in a terminal through NetworkManager. An `openvpn` you started by hand is left alone, and the dialog tells you it is running.

## Requirements

- Arch Linux with end-4's dots (illogical-impulse, Quickshell version)
- NetworkManager
- `networkmanager-openvpn`, for OpenVPN configs
- `kdialog`, for the file picker
- `rust`, to build the helper
- `git` and `jq`, for the installer

```bash
sudo pacman -S --needed networkmanager networkmanager-openvpn kdialog rust git jq
```

## Install

```bash
git clone https://github.com/Yeonkenmi/end4-vpn.git
cd end4-vpn
./install.sh
```

Run it as your normal user, without `sudo`. Then open the right sidebar: the VPN tile comes after your other tiles. Click its icon to switch the last used VPN on or off, or its text to open the dialog. If the tile isn't there yet, click the reload button at the top of the sidebar.

To move or resize the tile, click the pencil in the sidebar, like with any other tile.

### What it changes

Everything goes into `~/.config/quickshell/ii`:

- New files: the service, the tile, the dialog, and the helper in `scripts/vpn/`.
- Small changes in five end4 files, listed in [`installer/end4.patch`](installer/end4.patch).

It also adds the tile to `~/.config/illogical-impulse/config.json`. The original end4 files are kept in `~/.local/state/end4-vpn/original/`. If your end4 version is too different for the patch, the installer stops and changes nothing.

### Update

An end4 update can put its own files back, and the tile disappears. Run `./install.sh` again. For a new version of end4-vpn:

```bash
git pull
./install.sh
```

### Uninstall

```bash
./uninstall.sh
```

This undoes all of these changes. Your VPN profiles stay in NetworkManager. To delete those too, do it in the dialog before you uninstall.

## How it works

The sidebar never talks to the network itself. It asks a small Rust program, `end4-vpn-helper`, which checks the config and passes it to NetworkManager through `nmcli`.

![The sidebar's tile and dialog use the Vpn.qml service. It calls end4-vpn-helper, which makes every change through nmcli in NetworkManager. nmcli monitor reports changes back to the service.](docs/architecture.jpeg)

`Vpn.qml` waits for change events instead of checking on a timer, so it does next to nothing while the network is quiet.

## Safety

A VPN config can run programs on your computer. The helper refuses OpenVPN options such as `up`, `down`, and `plugin`, and the WireGuard hooks `PreUp`, `PostUp`, `PreDown`, and `PostDown`.

Keys and passwords go to the helper and to `nmcli` over stdin or through a temporary file only you can read, never as command arguments. They are not logged, and error messages name the option that is wrong, not its value. NetworkManager then stores them the way it stores Wi-Fi passwords. Certificates and keys from an OpenVPN config go to `~/.local/share/networkmanagement/certificates/nm-openvpn/`, and are deleted together with the profile.

The text of each config is kept in `~/.local/share/end4-vpn/configs/`, so you can edit it later. It includes the private key, and only your user can open it. Deleting the VPN in the dialog deletes it too. `./uninstall.sh` leaves it, like the VPN profiles.

## Limits

- For a VPN that was added before Edit existed, or with another program, Edit shows a config rebuilt from its NetworkManager settings. Comments in the original file are gone.
- An OpenVPN config has to include its certificates. One that points to separate files is refused.
- WireGuard's `FwMark`, and any `Table` other than `auto`, are refused because NetworkManager would treat them differently.
- The tile is only for the Android-style quick toggles, which end4 uses by default. The classic style doesn't show it.
- Tested on one computer so far.

## Development

```
src/          sidebar files: the service, the tile, and the dialog
installer/    the end4 patch, shared installer code, and the installer tests
helper/       the Rust program
prototype/    the dialog in its own window, and the UI tests
docs/         the diagram above
```

See the dialog in its own window, with fake data, in a temporary copy of your shell:

```bash
prototype/run.sh
```

Run every check:

```bash
./test.sh
```

It needs `xvfb-run` (from `xorg-server-xvfb`). The tests start their own NetworkManager in a sandbox without root, so your real connections are not touched. To run them before each push:

```bash
git config core.hooksPath .githooks
```

## License

[GPL-3.0](LICENSE), the same as dots-hyprland. `installer/end4.patch` contains parts of its code.

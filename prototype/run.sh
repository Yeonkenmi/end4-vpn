#!/usr/bin/env bash
# Usage: run.sh [scene] [screenshot.png]
# Scenes: list menu menu-on delete edit edit-old empty connecting error manual off add add-ok add-bad tile-on tile-off tile-empty tile-connecting
# VPN_TEST=ui runs the UI test instead. VPN_TEST=system runs the real service and helper, only
# inside helper/tests/sandbox.sh. VPN_TEST=sidebar does the same in end4's real sidebar, set up
# by install.sh. Tests and screenshots need xvfb-run.
# Runs in a throwaway copy of the end4 shell with its own config, state, cache and temp paths.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
user=${HOME_OUTSIDE:-$HOME}
live=${II_DIR:-$user/.config/quickshell/ii}
state=${XDG_STATE_HOME:-$user/.local/state}
work=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/vpn-proto.XXXXXX")
trap 'rm -rf "$work"' EXIT

case "${VPN_TEST:-}" in
system | sidebar)
    [ -n "${END4_VPN_SANDBOX:-}" ] || { echo "run this through helper/tests/sandbox.sh" >&2; exit 1; }
    ;;
esac

mkdir -p "$work/config/illogical-impulse" "$work/config/quickshell" "$work/state/quickshell/user/generated" "$work/cache"
cp "$user/.config/illogical-impulse/config.json" "$work/config/illogical-impulse/"
ii=$work/config/quickshell/ii
cp -r "$live" "$ii"
if [ "${VPN_TEST:-}" = sidebar ]; then
    if [ -d "$state/end4-vpn" ]; then cp -r "$state/end4-vpn" "$work/state/"; fi
    XDG_CONFIG_HOME=$work/config XDG_STATE_HOME=$work/state "$here/../install.sh"
    cp "$here/overlay/"{VpnTest,VpnSidebarTest}.qml "$ii/"
    cp "$here/overlay/vpn-sidebar.qml" "$ii/shell.qml"
    # Stands in for the file picker
    mkdir "$work/bin"
    printf 'client\nremote vpn.example.com 1194\n' >"$work/office.ovpn"
    printf '#!/bin/sh\nsleep 1.5\necho "%s"\n' "$work/office.ovpn" >"$work/bin/kdialog"
    chmod +x "$work/bin/kdialog"
    export PATH="$work/bin:$PATH"
else
    cp -r "$here/../src/." "$here/overlay/." "$ii/"
    mv "$ii/vpn-prototype.qml" "$ii/shell.qml"
fi
if [ "${VPN_TEST:-}" = system ]; then
    cp "$here/../src/services/Vpn.qml" "$ii/services/Vpn.qml"
    install -D "$here/../helper/target/debug/end4-vpn-helper" "$ii/scripts/vpn/end4-vpn-helper"
fi
sed -i "s#/tmp/quickshell#$work/tmp#g" "$ii/modules/common/Directories.qml"
cp "${COLORS:-$state/quickshell/user/generated/colors.json}" "$work/state/quickshell/user/generated/colors.json"

export VPN_SCENE=${1:-list}
[ -n "${VPN_TEST:-}" ] && export VPN_SCENE=tile-empty
export XDG_CONFIG_HOME="$work/config" XDG_STATE_HOME="$work/state" XDG_CACHE_HOME="$work/cache"

if [ -n "${2:-}" ] || [ -n "${VPN_TEST:-}" ]; then
    # Virtual screen, cut off from the running desktop.
    # Each run starts from its own high number: -a alone picks the same one when two runs start
    # together, and -d can take over the display of the running desktop.
    [ -n "${2:-}" ] && export VPN_SHOT=$(realpath -m "$2")
    # Mesa would write its cache into $work again after the cleanup.
    export MESA_SHADER_CACHE_DISABLE=true
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE QT_QPA_PLATFORM=xcb \
        xvfb-run -a -n "$((1000 + $$ % 10000))" -s "-screen 0 1280x900x24" qs -p "$ii"
else
    qs -p "$ii"
fi

#!/usr/bin/env bash
# Usage: run.sh [scene] [screenshot.png]
# Scenes: list expanded empty connecting error manual off add add-ok add-bad tile-on tile-off tile-empty tile-connecting
# VPN_TEST=1 runs the UI test instead. Tests and screenshots need xvfb-run.
# Runs in a throwaway copy of the end4 shell with its own config, state, cache and temp paths.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
live=${II_DIR:-$HOME/.config/quickshell/ii}
state=${XDG_STATE_HOME:-$HOME/.local/state}
work=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/vpn-proto.XXXXXX")
trap 'rm -rf "$work"' EXIT

cp -r "$live" "$work/ii"
cp -r "$here/overlay/." "$work/ii/"
mv "$work/ii/vpn-prototype.qml" "$work/ii/shell.qml"
sed -i "s#/tmp/quickshell#$work/tmp#g" "$work/ii/modules/common/Directories.qml"

mkdir -p "$work/config/illogical-impulse" "$work/state/quickshell/user/generated" "$work/cache"
cp "$HOME/.config/illogical-impulse/config.json" "$work/config/illogical-impulse/"
cp "${COLORS:-$state/quickshell/user/generated/colors.json}" "$work/state/quickshell/user/generated/colors.json"

export VPN_SCENE=${1:-list}
[ "${VPN_TEST:-}" = 1 ] && export VPN_SCENE=tile-empty
export XDG_CONFIG_HOME="$work/config" XDG_STATE_HOME="$work/state" XDG_CACHE_HOME="$work/cache"

if [ -n "${2:-}" ] || [ "${VPN_TEST:-}" = 1 ]; then
    # Virtual screen, cut off from the running desktop.
    # Each run starts from its own high number: -a alone picks the same one when two runs start
    # together, and -d can take over the display of the running desktop.
    [ -n "${2:-}" ] && export VPN_SHOT=$(realpath -m "$2")
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE QT_QPA_PLATFORM=xcb \
        xvfb-run -a -n "$((1000 + $$ % 10000))" -s "-screen 0 1280x900x24" qs -p "$work/ii"
else
    qs -p "$work/ii"
fi

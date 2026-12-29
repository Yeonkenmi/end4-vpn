#!/usr/bin/env bash
# Usage: run.sh [scene] [screenshot.png]
# Scenes: list expanded empty connecting error manual off add add-ok add-bad tile-on tile-off tile-empty tile-connecting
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

[ -n "${2:-}" ] && export VPN_SHOT=$(realpath -m "$2") QT_QPA_PLATFORM=${QT_QPA_PLATFORM:-offscreen}
export VPN_SCENE=${1:-list}
XDG_CONFIG_HOME="$work/config" XDG_STATE_HOME="$work/state" XDG_CACHE_HOME="$work/cache" qs -p "$work/ii"

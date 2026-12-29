#!/usr/bin/env bash
# Tests install.sh and uninstall.sh on throwaway copies of end4. Never touches the real one.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
live=${II_DIR:-$HOME/.config/quickshell/ii}
work=$(mktemp -d) || exit 1
trap 'rm -rf "${work:?}"' EXIT
panel=modules/ii/sidebarRight/quickToggles/AndroidQuickPanel.qml
content=modules/ii/sidebarRight/SidebarRightContent.qml
failures=0

real_state=${XDG_STATE_HOME:-$HOME/.local/state}/end4-vpn
export XDG_CONFIG_HOME=$work/config XDG_STATE_HOME=$work/state
ii=$XDG_CONFIG_HOME/quickshell/ii
config=$XDG_CONFIG_HOME/illogical-impulse/config.json

check() { # name, command...
    if "${@:2}"; then echo "PASS $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi
}
fresh() {
    rm -rf "${work:?}/config" "${work:?}/state"
    mkdir -p "$(dirname "$config")" "$(dirname "$ii")"
    cp -r "$work/clean" "$ii"
    cat >"$config" <<'JSON'
{
  "sidebar": {
    "quickToggles": {
      "android": {
        "toggles": [
          {
            "size": 2,
            "type": "network"
          }
        ]
      }
    }
  }
}
JSON
    cp "$config" "$work/config.json"
}
install() { "$here/install.sh" >"$work/log" 2>&1; }
uninstall() { "$here/uninstall.sh" >"$work/log" 2>&1; }
refused() { ! "$@"; }
same() { diff -r "$1" "$2" >/dev/null; }
tiles() { jq '[.sidebar.quickToggles.android.toggles[] | select(.type == "vpn")] | length' "$config"; }
snapshot() { rm -rf "${work:?}/before"; cp -r "$ii" "$work/before"; }

# The clean copy is end4 without our changes, even if end4-vpn is installed for real
if [ -d "$real_state" ]; then
    mkdir -p "$XDG_CONFIG_HOME/quickshell" "$XDG_STATE_HOME"
    cp -r "$live" "$ii"
    cp -r "$real_state" "$XDG_STATE_HOME/"
    uninstall || { cat "$work/log"; exit 1; }
    mv "$ii" "$work/clean"
else
    cp -r "$live" "$work/clean"
fi

fresh
check "uninstall without an install is refused" refused uninstall
check "and changes nothing" same "$work/clean" "$ii"
check "installs" install
check "adds the tile" [ "$(tiles)" = 1 ]
check "helper runs" bash -c "printf 'client\nremote a.example.com\n' | '$ii/scripts/vpn/end4-vpn-helper' inspect | grep -q openvpn"
# NetworkManager lists an OpenVPN connection before the Wi-Fi it runs over
mkdir "$work/bin"
cat >"$work/bin/nmcli" <<'SH'
#!/bin/sh
case "$*" in
*TYPE,NAME*) printf 'vpn:work\n802-11-wireless:My Wi-Fi\ntun:tun0\n' ;;
*) printf 'work\nMy Wi-Fi\ntun0\n' ;;
esac
SH
chmod +x "$work/bin/nmcli"
network_name() {
    local command
    command=$(sed -n '/id: updateNetworkName/,/}/s/.*command: //p' "$ii/services/Network.qml" | jq -r '.[2]')
    PATH="$work/bin:$PATH" sh -c "$command"
}
check "Internet tile keeps the Wi-Fi name while a VPN is on" [ "$(network_name)" = "My Wi-Fi" ]
snapshot
check "installs again" install
check "a second install changes nothing" same "$work/before" "$ii"
check "the tile is not added twice" [ "$(tiles)" = 1 ]
check "uninstalls" uninstall
check "every end4 file is back exactly" same "$work/clean" "$ii"
check "the settings are back exactly" cmp -s "$work/config.json" "$config"
check "no state is left" [ ! -e "$XDG_STATE_HOME/end4-vpn" ]

fresh
sed -i 's/availableToggleTypes: \["network"/availableToggleTypes: ["changed"/' "$ii/$panel"
snapshot
check "stops when end4 no longer matches" refused install
check "says which file" grep -q "$panel" "$work/log"
check "and changes nothing" same "$work/before" "$ii"
check "not even the settings" cmp -s "$work/config.json" "$config"

fresh
echo "// mine" >"$ii/services/Vpn.qml"
snapshot
check "never overwrites a file it didn't make" refused install
check "and leaves it alone" same "$work/before" "$ii"

# An end4 update puts its own files back, and changes some
fresh
install
cp "$work/clean/$content" "$ii/$content"
sed -i '1i // new line from an update' "$ii/$content"
check "installs again after an end4 update" install
check "the updated file has both changes" bash -c "grep -q showVpnDialog '$ii/$content' && grep -q 'from an update' '$ii/$content'"
check "uninstalls after the update" uninstall
sed -i '1d' "$ii/$content"
check "and keeps the updated file" same "$work/clean" "$ii"

fresh
install
sed -i 's/function onOpenVpnDialog/function changedByHand/' "$ii/$content"
snapshot
check "uninstall stops when our lines were edited" refused uninstall
check "and changes nothing" same "$work/before" "$ii"

fresh
install
echo "../../precious" >>"$XDG_STATE_HOME/end4-vpn/files"
echo keep >"$ii/../../precious"
check "never deletes outside the shell folder" refused uninstall
check "and the other file is still there" [ -f "$ii/../../precious" ]

fresh
install
jq 'del(.sidebar.quickToggles.android.toggles[] | select(.type == "vpn"))' "$config" >"$work/x" && cp "$work/x" "$config"
install
check "a tile the user removed stays away" [ "$(tiles)" = 0 ]

fresh
snapshot
chmod 555 "$ii/services"
check "fails when a folder is read-only" refused install
chmod 755 "$ii/services"
check "and puts everything back" same "$work/before" "$ii"

fresh
rm "${config:?}"
check "installs without a settings file" install
check "and explains how to add the tile" grep -q pencil "$work/log"

echo "DONE failures=$failures"
[ "$failures" -eq 0 ]

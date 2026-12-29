#!/usr/bin/env bash
# Runs a command next to a private NetworkManager. It has its own network, message bus, /run,
# /tmp and settings, so the computer's real connections are never touched. Needs no root.
#   tests/sandbox.sh cargo test --test network_manager -- --ignored
set -euo pipefail
if [ -z "${END4_VPN_SANDBOX:-}" ]; then
    export END4_VPN_SANDBOX=1 LC_ALL=C HOME_OUTSIDE=$HOME
    export CARGO_HOME=${CARGO_HOME:-$HOME/.cargo}
    exec timeout -k 2 "${SANDBOX_TIMEOUT:-90}" \
        unshare -Urnm --pid --fork --mount-proc --kill-child "$(realpath "$0")" "$@" </dev/null
fi

for dir in /run /tmp /etc/NetworkManager /var/lib/NetworkManager /root; do
    mount -t tmpfs tmpfs "$dir"
done
# nmcli only trusts VPN plugins owned by root, which means files owned by this sandbox
cp -r /usr/lib/NetworkManager /run/nm-lib
mount --bind /run/nm-lib /usr/lib/NetworkManager
mkdir -p /run/dbus /run/NetworkManager /etc/NetworkManager/system-connections
mkdir -m 700 /run/user
export HOME=/root XDG_RUNTIME_DIR=/run/user
unset XDG_DATA_HOME XDG_CONFIG_HOME DBUS_SYSTEM_BUS_ADDRESS

cat >/run/bus.conf <<'XML'
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>system</type>
  <listen>unix:path=/run/dbus/system_bus_socket</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow user="*"/>
    <allow own="*"/>
    <allow send_type="method_call"/>
    <allow send_type="signal"/>
    <allow send_requested_reply="true" send_type="method_return"/>
    <allow send_requested_reply="true" send_type="error"/>
    <allow receive_type="method_call"/>
    <allow receive_type="method_return"/>
    <allow receive_type="signal"/>
    <allow receive_type="error"/>
  </policy>
</busconfig>
XML
cat >/etc/NetworkManager/NetworkManager.conf <<'CONF'
[main]
plugins=keyfile
auth-polkit=false
dns=none
rc-manager=unmanaged
CONF

ip link set lo up
dbus-daemon --config-file=/run/bus.conf --nofork --nopidfile >/run/bus.log 2>&1 &
for _ in $(seq 50); do [ -S /run/dbus/system_bus_socket ] && break; sleep 0.1; done
NetworkManager --no-daemon >/run/nm.log 2>&1 &
for _ in $(seq 50); do timeout 1 nmcli general status >/dev/null 2>&1 && break; sleep 0.1; done
"$@"

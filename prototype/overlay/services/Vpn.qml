pragma Singleton

import QtQuick
import Quickshell

/**
 * PROTOTYPE: fake data only. Never calls nmcli or touches the network.
 * state: "off" | "connecting" | "on" | "error"
 */
Singleton {
    id: root

    property list<var> profiles: []
    property string lastId: ""
    property bool manualTunnel: false // openvpn started outside NetworkManager

    readonly property var active: profiles.find(p => p.state === "on") ?? null
    readonly property var pending: profiles.find(p => p.state === "connecting") ?? null
    readonly property var failed: profiles.find(p => p.state === "error") ?? null

    readonly property string materialSymbol: profiles.length === 0 ? "vpn_key_off" : (pending || failed) ? "vpn_key_alert" : "vpn_key"

    function patch(id, changes) {
        profiles = profiles.map(p => p.id === id ? Object.assign({}, p, changes) : p);
    }

    function connect(id) {
        // One VPN at a time
        profiles = profiles.map(p => Object.assign({}, p, { state: p.id === id ? "connecting" : "off", address: "", error: "" }));
        lastId = id;
        connectTimer.restart();
    }

    function disconnect(id) {
        connectTimer.stop();
        patch(id, { state: "off", address: "" });
    }

    function toggleLast() {
        const current = active ?? pending;
        if (current) disconnect(current.id);
        else if (profiles.length > 0) connect(profiles.some(p => p.id === lastId) ? lastId : profiles[0].id);
    }

    function remove(id) {
        profiles = profiles.filter(p => p.id !== id);
    }

    function detect(text) {
        if (/^\s*\[Interface\]/m.test(text) && /^\s*PrivateKey\s*=/m.test(text)) return { type: "WireGuard", needsLogin: false };
        if (/^\s*remote\s+\S+/m.test(text)) return { type: "OpenVPN", needsLogin: /^\s*auth-user-pass\s*$/m.test(text) };
        return null;
    }

    function add(name, info) {
        profiles = [...profiles, { id: `${name}-${Date.now()}`, name: name, type: info.type, state: "off", address: "", error: "", splitOnly: info.type === "OpenVPN" }];
    }

    Timer {
        id: connectTimer
        interval: 1500
        onTriggered: if (root.pending) root.patch(root.pending.id, { state: "on", address: "10.0.0.2" })
    }
}

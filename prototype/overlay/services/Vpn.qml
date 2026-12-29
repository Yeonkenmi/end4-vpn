pragma Singleton

import QtQuick
import Quickshell

/**
 * Stands in for src/services/Vpn.qml: same interface, fake data. Never touches the network.
 * state: "off" | "connecting" | "on" | "error"
 */
Singleton {
    id: root

    property list<var> profiles: []
    property string lastId: ""
    property bool manualTunnel: false
    property string problem: ""
    property var inspection: null
    property bool saving: false
    property string saveError: ""
    signal saved()
    signal filePicked(string name, string text)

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

    function refresh() {}
    function pickFile() { filePicked("picked", "[Interface]\nPrivateKey = EXAMPLE\n"); }
    function explain(answer) { return Translation.tr("Not an OpenVPN or WireGuard config"); }
    function setSplitOnly(id, splitOnly) { patch(id, { splitOnly: splitOnly }); }

    function inspect(text) {
        if (text.trim().length === 0) inspection = null;
        else if (/^\s*\[Interface\]/m.test(text)) inspection = { ok: true, type: "wireguard", needs_login: false };
        else if (/^\s*remote\s+\S+/m.test(text)) inspection = { ok: true, type: "openvpn", needs_login: /^\s*auth-user-pass\s*$/m.test(text) };
        else inspection = { ok: false, error: "unrecognized" };
    }

    function add(name, text, user, password) {
        const type = text.includes("[Interface]") ? "WireGuard" : "OpenVPN";
        profiles = [...profiles, { id: `${name}-${Date.now()}`, name: name, type: type, state: "off", address: "", error: "", splitOnly: type === "OpenVPN" }];
        saved();
    }

    Timer {
        id: connectTimer
        interval: 1500
        onTriggered: if (root.pending) root.patch(root.pending.id, { state: "on", address: "10.0.0.2" })
    }
}

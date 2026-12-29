pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import qs
import Quickshell
import Quickshell.Io

/**
 * VPN profiles in NetworkManager, through end4-vpn-helper.
 * What is shown always comes from NetworkManager, so changes made in a terminal show up too.
 * Profile state: "off" | "connecting" | "on" | "error"
 */
Singleton {
    id: root

    readonly property string helper: Quickshell.shellPath("scripts/vpn/end4-vpn-helper")

    property var listed: []
    property bool manualTunnel: false // openvpn started outside NetworkManager
    property string problem: "" // why the list can't be read

    // What the user asked for last. NetworkManager itself does not remember failures.
    property string connectingId: ""
    property string failedId: ""
    property string failedText: ""

    readonly property var profiles: listed.map(p => Object.assign({}, p, {
        splitOnly: p.split_only,
        state: p.id === connectingId ? "connecting" : p.id === failedId && p.state === "off" ? "error" : p.state,
        error: p.id === failedId ? failedText : ""
    }))
    readonly property var active: profiles.find(p => p.state === "on") ?? null
    readonly property var pending: profiles.find(p => p.state === "connecting") ?? null
    readonly property var failed: profiles.find(p => p.state === "error") ?? null
    readonly property string materialSymbol: profiles.length === 0 ? "vpn_key_off" : (pending || failed) ? "vpn_key_alert" : "vpn_key"

    // Add view
    property var inspection: null // { ok, type, needs_login, error, detail }
    property bool saving: false
    property string saveError: ""
    property var draft: null // { name, text, editId } from the file picker, until the view takes it
    property var stored: null // { id, text } while a profile is edited. text is empty if it can't be shown
    signal saved()

    function connect(id) {
        failedId = "";
        connectingId = id;
        run(["connect", id], "", answer => {
            // Another choice was made in the meantime
            if (connectingId !== id) return;
            if (answer.ok) showState(id, "on");
            connectingId = "";
            if (!answer.ok) fail(id, answer);
        });
    }

    function disconnect(id) {
        if (connectingId === id) connectingId = "";
        failedId = "";
        showState(id, "off");
        run(["disconnect", id], "", answer => {
            if (!answer.ok) fail(id, answer);
        });
    }

    function toggleLast() {
        const current = active ?? pending;
        if (current) {
            disconnect(current.id);
        } else if (profiles.length > 0) {
            connect(profiles.reduce((a, b) => b.last_used > a.last_used ? b : a).id);
        }
    }

    function remove(id) {
        if (connectingId === id) connectingId = "";
        run(["remove", id], "", answer => {
            if (!answer.ok) fail(id, answer);
        });
    }

    function inspect(text) {
        inspection = null;
        saveError = "";
        inspectDelay.text = text;
        if (text.trim().length > 0) inspectDelay.restart();
        else inspectDelay.stop();
    }

    function add(name, text, user, password) {
        save("import", [name], text, user, password);
    }

    // An empty text keeps the config, and an empty user keeps the login
    function edit(id, name, text, user, password, splitOnly) {
        if (failedId === id) failedId = "";
        save("edit", [...(splitOnly ? [] : ["--all-traffic"]), id, name], text, user, password);
    }

    function save(command, args, text, user, password) {
        const login = user.length > 0;
        saveError = "";
        saving = true;
        run([command, ...(login ? ["--login"] : []), ...args], (login ? `${user}\n${password}\n` : "") + text, answer => {
            saving = false;
            if (answer.ok) saved();
            else saveError = explain(answer);
        });
    }

    function openConfig(id) {
        run(["config", id], "", answer => {
            stored = { id: id, text: answer.config ?? "" };
        });
    }

    function pickFile(editId) {
        picker.editId = editId;
        picker.running = true;
    }

    // Shows the expected result at once. The next refresh replaces it with the real one.
    function showState(id, state) {
        listed = listed.map(p => Object.assign({}, p, { state: p.id === id ? state : "off", address: "" }));
    }

    function refresh() {
        lister.again = lister.running;
        lister.running = true;
    }

    function fail(id, answer) {
        failedText = explain(answer);
        failedId = id;
    }

    function explain(answer) {
        const detail = answer.detail ?? "";
        switch (answer.error) {
        case "offline": return Translation.tr("No network. Connect to the internet, then try again.");
        case "unreachable": return Translation.tr("Couldn't reach the server. Check your internet, then try again.");
        case "login_failed": return Translation.tr("The server didn't accept the login. Delete this profile and add it again with the right one.");
        case "connect_failed": return Translation.tr("Couldn't connect. The config may be out of date.");
        case "disconnect_failed": return Translation.tr("Couldn't disconnect. Try again.");
        case "no_such_profile": return Translation.tr("This profile no longer exists.");
        case "blocked": return Translation.tr("This config runs its own programs (%1), so it can't be added.").arg(detail);
        case "needs_file": return Translation.tr("This config needs a separate file (%1). Ask for one with everything included.").arg(detail);
        case "missing": return Translation.tr("%1 is missing from this config.").arg(detail);
        case "invalid": return Translation.tr("%1 in this config isn't valid.").arg(detail);
        case "unsupported": return Translation.tr("%1 in this config isn't supported.").arg(detail);
        case "unclosed_block":
        case "unclosed_quote": return Translation.tr("This config is cut off. Paste all of it.");
        case "too_large": return Translation.tr("This file is too large to be a VPN config.");
        case "bad_name": return Translation.tr("Use a name of up to 64 characters.");
        case "bad_login": return Translation.tr("Enter both a username and a password.");
        case "no_openvpn_plugin": return Translation.tr("Install networkmanager-openvpn first.");
        case "no_network_manager": return Translation.tr("NetworkManager isn't running.");
        case "save_failed": return Translation.tr("NetworkManager couldn't save this.");
        case "still_on": return Translation.tr("Turn this VPN off first.");
        case "remove_failed": return Translation.tr("Couldn't delete this profile completely.");
        case "helper_failed": return Translation.tr("The VPN helper didn't start. Install end4-vpn again.");
        default: return Translation.tr("Not an OpenVPN or WireGuard config");
        }
    }

    // The input goes over stdin, because arguments are visible to every user on the computer
    function run(args, input, done) {
        const job = jobComponent.createObject(root, { command: [helper, ...args], input: input, done: done });
        job.running = true;
    }

    function parse(text) {
        try {
            return JSON.parse(text);
        } catch (error) {
            return { ok: false, error: "helper_failed" };
        }
    }

    Component {
        id: jobComponent
        Process {
            id: job
            property string input
            property var done
            property bool finished: false
            function finish(text) {
                if (finished) return;
                finished = true;
                done(root.parse(text));
                root.refresh();
                destroy(1000);
            }
            stdinEnabled: true
            stdout: StdioCollector {
                onStreamFinished: job.finish(text)
            }
            onStarted: {
                write(input);
                input = "";
                stdinEnabled = false;
            }
            // A program that can't start never closes its output
            onRunningChanged: if (!running) Qt.callLater(() => job.finish(""))
        }
    }

    Process {
        id: lister
        property bool again: false
        property bool answered: false
        running: true
        command: [root.helper, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                lister.answered = true;
                const answer = root.parse(text);
                root.problem = answer.ok ? "" : root.explain(answer);
                if (!answer.ok) return;
                root.listed = answer.profiles;
                root.manualTunnel = answer.manual;
                if (answer.profiles.some(p => p.state === "on" && p.address === "")) addressDelay.restart();
            }
        }
        onRunningChanged: {
            if (running) {
                answered = false;
                return;
            }
            Qt.callLater(() => {
                if (!answered && !running) root.problem = root.explain(root.parse(""));
            });
            if (again) {
                again = false;
                running = true;
            }
        }
    }

    // NetworkManager says "connected" a moment before the address is there
    Timer {
        id: addressDelay
        interval: 500
        onTriggered: root.refresh()
    }

    Process {
        id: monitor
        running: true
        command: ["nmcli", "monitor"]
        stdout: SplitParser {
            onRead: root.refresh()
        }
        onExited: monitorRestart.start()
    }
    Timer {
        id: monitorRestart
        interval: 5000
        onTriggered: monitor.running = true
    }

    Timer {
        id: inspectDelay
        property string text
        interval: 200
        onTriggered: {
            const checked = text;
            root.run(["inspect"], checked, answer => {
                if (checked !== inspectDelay.text) return;
                const file = answer.external_files?.[0];
                root.inspection = file ? { ok: false, error: "needs_file", detail: file } : answer;
            });
        }
    }

    Process {
        id: picker
        property string editId: ""
        command: ["kdialog", "--title", Translation.tr("Choose a VPN config"), "--getopenfilename", Quickshell.env("HOME"), "VPN (*.ovpn *.conf)"]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = text.trim();
                if (path.length === 0) return;
                pickedFile.path = "";
                pickedFile.path = path;
            }
        }
    }
    FileView {
        id: pickedFile
        printErrors: false
        onLoaded: {
            root.draft = { name: path.split("/").pop().replace(/\.(ovpn|conf)$/i, ""), text: text(), editId: picker.editId };
            // The sidebar closes when the file picker takes the focus
            GlobalStates.sidebarRightOpen = true;
        }
        onLoadFailed: root.saveError = Translation.tr("Couldn't open that file.")
    }
}

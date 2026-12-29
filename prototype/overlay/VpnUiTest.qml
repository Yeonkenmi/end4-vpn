import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common

/**
 * Drives the prototype with real mouse and keyboard events, then quits.
 * Prints "PASS name" / "FAIL name" lines and "DONE failures=N" for test.sh to read.
 */
Item {
    id: root
    required property Item area
    required property var tile
    required property var app
    property int failures: 0
    property int current: -1

    TestEvent { id: input }

    function find(match, from) {
        const item = from ?? area;
        if (!item.visible) return null;
        if (match(item)) return item;
        for (const child of item.children) {
            const hit = find(match, child);
            if (hit) return hit;
        }
        return null;
    }
    function dialog() { return find(i => i.backgroundHeight !== undefined && i.adding !== undefined); }
    function button(text) { return find(i => i.buttonText === text && i.colEnabled !== undefined, dialog()); }
    function row(name) { return find(i => i.profile?.name === name, dialog()); }
    function toggle(name) { return find(i => i.activeColor !== undefined, row(name)); }
    function field(hint) { return find(i => i.placeholderText === hint, dialog()); }
    function click(item, x) {
        if (!item) return check("item to click exists", false);
        input.mouseClick(item, x ?? item.width / 2, Math.min(item.height / 2, 24), Qt.LeftButton, Qt.NoModifier, 40);
    }
    function key(code) { input.keyClick(code, Qt.NoModifier, 40); }
    function check(name, ok) {
        console.log(ok ? "PASS" : "FAIL", name);
        if (!ok) failures++;
    }

    function luminance(c) {
        const f = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
    }
    function contrast(a, b) {
        const x = luminance(a), y = luminance(b);
        return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
    }
    function checkContrast(name, a, b, least) {
        const ratio = contrast(a, b);
        check(`contrast ${name} ${ratio.toFixed(2)} >= ${least}`, ratio >= least);
    }

    readonly property var steps: [
        // Journey: first VPN, from an empty dialog to connected and back
        () => { area.Window.window.requestActivate(); check("tile says not set up", tile.statusText === "Not set up"); click(tile, 20); },
        () => { check("tile icon opens the dialog when empty", dialog() !== null); click(button("Add VPN")); },
        () => { check("add view opens", dialog().adding); check("save is off at first", !button("Save").enabled); dialog().importView.configText = "hello"; },
        () => {
            check("save is off for a bad config", !button("Save").enabled);
            dialog().importView.configText = "client\nremote vpn.example.com\nauth-user-pass\n";
            dialog().importView.profileName = "first";
        },
        () => { check("login fields appear", field("Username") !== null && field("Password") !== null); check("password is hidden", field("Password").echoMode === TextInput.Password); check("save waits for the login", !button("Save").enabled); field("Username").text = "u"; field("Password").text = "p"; },
        () => { click(button("Save")); },
        () => { check("profile is saved", row("first") !== null); check("a new profile starts off", Vpn.active === null && Vpn.pending === null); click(toggle("first")); },
        () => { check("tile shows connecting", tile.statusText === "Connecting..."); },
        () => {}, () => {}, () => {}, () => {}, () => {},
        () => { check("connected", Vpn.active?.name === "first"); check("tile shows the profile", tile.statusText === "first" && tile.toggled); Vpn.add("second", { type: "WireGuard" }); },
        () => { click(toggle("second")); },
        () => { check("only one VPN at a time", !toggle("first").checked && toggle("second").checked); click(toggle("second")); },
        () => { check("switch turns it off", Vpn.active === null && Vpn.pending === null && !toggle("second").checked); click(row("second"), 60); },
        // Deleting
        () => {}, () => { click(button("Delete")); },
        () => { check("delete asks first", row("second") !== null && button("Cancel") !== null); click(button("Cancel")); },
        () => { check("cancel keeps the profile", row("second") !== null); click(button("Delete")); },
        () => { click(button("Delete")); },
        () => { check("delete removes it", Vpn.profiles.length === 1); Vpn.add("a-very-long-profile-name-that-does-not-fit-in-the-dialog-at-all", { type: "OpenVPN" }); },
        // Layout with long text
        () => {
            const s = toggle("a-very-long-profile-name-that-does-not-fit-in-the-dialog-at-all");
            const right = s ? s.mapToItem(dialog(), s.width, 0).x : 9999;
            check("long names keep the switch inside", right <= (dialog().width + dialog().backgroundWidth) / 2);
            dialog().forceActiveFocus();
        },
        // Keyboard only
        () => { key(Qt.Key_Tab); },
        () => { const f = area.Window.activeFocusItem; check("tab reaches a control", f !== null && f.visualFocus === true); check("focused control is marked", f !== null && find(i => i.objectName === "focusRing", f) !== null); key(Qt.Key_Tab); },
        () => {
            const f = area.Window.activeFocusItem;
            check("tab moves on to the switch", f === toggle("first"));
            check("focused switch is marked", f !== null && find(i => i.objectName === "focusRing", f) !== null);
            key(Qt.Key_Space);
        },
        () => {
            check("space flips the switch", Vpn.pending?.name === "first");
            dialog().forceActiveFocus();
        },
        ...Array.from({ length: 9 }, () => () => key(Qt.Key_Tab)),
        () => { check("tab wraps around inside the dialog", dialog().contains(area.Window.activeFocusItem)); toggle("first").forceActiveFocus(); input.keyClick(Qt.Key_Backtab, Qt.ShiftModifier, 40); },
        () => { check("shift+tab goes back to the row", area.Window.activeFocusItem === row("first")); input.keyClick(Qt.Key_Backtab, Qt.ShiftModifier, 40); },
        () => { check("shift+tab on the first control stays inside", dialog().contains(area.Window.activeFocusItem) && area.Window.activeFocusItem !== row("first")); key(Qt.Key_Escape); },
        () => {
            check("escape closes the dialog", !app.dialogShown);
            const c = Appearance.colors, dialogColor = Appearance.m3colors.m3surfaceContainerHigh;
            checkContrast("text", c.colOnSurfaceVariant, dialogColor, 4.5);
            checkContrast("buttons", c.colPrimary, dialogColor, 4.5);
            checkContrast("error text", c.colError, dialogColor, 4.5);
            checkContrast("notice", c.colOnPrimaryContainer, c.colPrimaryContainer, 4.5);
            checkContrast("focus ring", c.colSecondary, dialogColor, 3);
            checkContrast("switch outline", Appearance.m3colors.m3outline, dialogColor, 3);
        }
    ]

    Timer {
        interval: 350
        running: true
        repeat: true
        onTriggered: {
            root.current++;
            if (root.current >= root.steps.length) {
                console.log(`DONE failures=${root.failures}`);
                Qt.quit();
                running = false;
                return;
            }
            try {
                root.steps[root.current]();
            } catch (error) {
                root.check(`step ${root.current}: ${error}`, false);
            }
        }
    }
}

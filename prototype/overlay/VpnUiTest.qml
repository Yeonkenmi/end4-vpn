import QtQuick
import qs.services
import qs.modules.common

// The dialog on its own, with fake data.
VpnTest {
    steps: [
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
        () => { check("connected", Vpn.active?.name === "first"); check("tile shows the profile", tile.statusText === "first" && tile.toggled); Vpn.add("second", "[Interface]", "", ""); },
        () => { click(toggle("second")); },
        () => { check("only one VPN at a time", !toggle("first").checked && toggle("second").checked); click(toggle("second")); },
        () => { check("switch turns it off", Vpn.active === null && Vpn.pending === null && !toggle("second").checked); click(row("second"), 60); },
        // Deleting
        () => {}, () => { click(button("Delete")); },
        () => { check("delete asks first", row("second") !== null && button("Cancel") !== null); click(button("Cancel")); },
        () => { check("cancel keeps the profile", row("second") !== null); click(button("Delete")); },
        () => { click(button("Delete")); },
        () => { check("delete removes it", Vpn.profiles.length === 1); Vpn.add("a-very-long-profile-name-that-does-not-fit-in-the-dialog-at-all", "remote a", "", ""); },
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
}

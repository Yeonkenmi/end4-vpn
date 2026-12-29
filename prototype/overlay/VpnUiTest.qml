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
        () => { check("connected", Vpn.active?.name === "first"); check("tile shows the profile", tile.statusText === "first" && tile.toggled); rightClick(row("first")); },
        // A VPN that is on can't be deleted
        () => { check("right click opens the menu", menuItem("Delete") !== null); check("edit and delete are off while the VPN is on", !menuItem("Edit").enabled && !menuItem("Delete").enabled); check("and the menu says why", find(i => i.text === "Turn this VPN off first", menu()) !== null); key(Qt.Key_Escape); },
        () => { check("escape closes only the menu", !menu() && dialog() !== null && app.dialogShown); Vpn.add("second", "[Interface]", "", ""); },
        () => { click(toggle("second")); },
        () => { check("only one VPN at a time", !toggle("first").checked && toggle("second").checked); click(toggle("second")); },
        () => { check("switch turns it off", Vpn.active === null && Vpn.pending === null && !toggle("second").checked); rightClick(row("second")); },
        // Deleting
        () => {
            const box = find(i => i.objectName === "vpnMenuBox", menu()), corner = box.mapToItem(dialog(), 0, 0);
            check("menu stays inside the dialog", corner.x >= (dialog().width - dialog().backgroundWidth) / 2 && corner.x + box.width <= (dialog().width + dialog().backgroundWidth) / 2);
            click(menuItem("Delete"));
        },
        () => { check("menu closes", !menu()); check("delete asks first", row("second") !== null && button("Cancel") !== null); click(button("Cancel")); },
        () => { check("cancel keeps the profile", row("second") !== null && !button("Cancel")); rightClick(row("second")); },
        () => { click(row("first"), 60); },
        () => { check("a click next to the menu only closes it", !menu() && dialog() !== null); click(row("first"), 60); },
        () => { check("left click opens the menu too", menuItem("Delete") !== null); click(menuItem("Edit")); },
        // Editing
        () => {
            const form = dialog().importView;
            check("edit shows the saved name and config", form?.profileName === "first" && form.configText.startsWith("client\nremote vpn"));
            check("the saved login can stay", field("Username") !== null && button("Save").enabled);
            check("everything fits", button("Save").mapToItem(dialog(), 0, button("Save").height).y <= (dialog().height + dialog().backgroundHeight) / 2);
            field("Username").text = "x";
        },
        () => { check("half a login can't be saved", !button("Save").enabled); field("Username").text = ""; dialog().importView.configText = "hello"; },
        () => { check("a bad config can't be saved", !button("Save").enabled); dialog().importView.configText = "client\nremote other.example.com\n"; dialog().importView.profileName = "renamed"; click(find(i => i.activeColor !== undefined, dialog().importView)); },
        () => { check("no login fields without a login", !field("Username")); click(button("Save")); },
        () => { check("edit saves the name and route", row("renamed") !== null && !row("first") && !row("renamed").profile.splitOnly); check("and the config", row("renamed").profile.config.includes("other.example.com")); rightClick(row("second")); },
        () => { click(menuItem("Edit")); },
        () => { check("WireGuard has no route switch", find(i => i.activeColor !== undefined, dialog().importView) === null); dialog().importView.profileName = "no"; click(button("Cancel")); },
        () => { check("cancel changes nothing", row("second") !== null); Vpn.edit(row("renamed").profile.id, "first", "", "", "", true); },
        () => { row("second").forceActiveFocus(Qt.TabFocusReason); key(Qt.Key_Menu); },
        () => { check("menu key opens the menu", menuItem("Delete") !== null); key(Qt.Key_Tab); },
        () => { key(Qt.Key_Tab); },
        () => { check("tab stays inside the menu", area.Window.activeFocusItem === menuItem("Delete")); key(Qt.Key_Space); },
        () => { check("cancel has the focus first", area.Window.activeFocusItem === button("Cancel")); },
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
            checkContrast("menu text", Appearance.m3colors.m3onSurface, Appearance.m3colors.m3surfaceContainerHighest, 4.5);
            checkContrast("menu delete", c.colError, Appearance.m3colors.m3surfaceContainerHighest, 4.5);
            checkContrast("menu hint", c.colOnSurfaceVariant, Appearance.m3colors.m3surfaceContainerHighest, 4.5);
            checkContrast("notice", c.colOnPrimaryContainer, c.colPrimaryContainer, 4.5);
            checkContrast("focus ring", c.colSecondary, dialogColor, 3);
            checkContrast("switch outline", Appearance.m3colors.m3outline, dialogColor, 3);
        }
    ]
}

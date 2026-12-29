import QtQuick
import Quickshell
import qs
import qs.services

// end4's sidebar with the changes from install.sh. Needs the sandbox.
VpnTest {
    id: root
    readonly property string key: "k".repeat(42) + "A="
    readonly property string wireguard: `[Interface]\nPrivateKey = ${key}\nAddress = 10.9.0.2/32\n[Peer]\nPublicKey = ${key}\nEndpoint = 192.0.2.1:51820\nAllowedIPs = 10.0.0.0/8\n`
    function vpnTile() { return find(i => i.buttonData?.type === "vpn"); }
    function shoot(name) {
        if (app.shot) area.grabToImage(r => r.saveToFile(app.shot.replace(".png", `-${name}.png`)));
    }

    steps: [
        () => { if (!vpnTile() || !area.Window.window) return false; area.Window.window.requestActivate(); },
        () => {},
        () => {
            const tile = vpnTile(), other = find(i => i.buttonData?.type === "network");
            check("the helper answers", Vpn.problem === "");
            check("tile is as wide as Internet", Math.abs(tile.width - other.width) < 2);
            check("tile fits in the sidebar", tile.mapToItem(area, tile.width, 0).x <= area.width);
            check("tile says not set up", tile.statusText === "Not set up");
            click(tile, 20);
        },
        () => { check("tile icon opens the dialog when empty", dialog() !== null); click(button("Done")); },
        () => { if (dialog()) return false; check("done closes the dialog", !area.showVpnDialog); click(vpnTile(), vpnTile().width - 20); },
        () => { check("tile text opens the dialog", dialog() !== null); click(button("Add VPN")); },
        // The file picker takes the focus, and end4 closes the sidebar
        () => { click(button("Choose file")); },
        () => { GlobalStates.sidebarRightOpen = false; },
        () => { check("closing the sidebar closes the dialog", !area.showVpnDialog); },
        () => { if (!GlobalStates.sidebarRightOpen || !dialog()?.importView) return false; check("a picked file brings the sidebar back", dialog().adding); check("and is filled in", dialog().importView.profileName === "office" && dialog().importView.configText.startsWith("client")); check("and is kept nowhere else", Vpn.draft === null); },
        () => { dialog().importView.configText = wireguard; dialog().importView.profileName = "wg"; },
        () => { if (!button("Save").enabled) return false; click(button("Save")); },
        () => { if (!row("wg")) return false; click(toggle("wg")); },
        () => { if (!Vpn.active?.address) return false; check("tile shows the connected VPN", vpnTile().statusText === "wg" && vpnTile().toggled); shoot("dialog"); click(button("Done")); },
        () => { check("Internet tile doesn't show the VPN", Network.networkName !== "wg"); },
        () => { if (dialog()) return false; shoot("tile"); },
        () => { click(vpnTile(), 20); },
        () => { if (Vpn.active) return false; check("tile icon turns the VPN off", vpnTile().statusText === "Not connected"); click(vpnTile(), vpnTile().width - 20); },
        () => { rightClick(row("wg")); },
        () => { click(menuItem("Edit")); },
        () => { click(button("Choose file")); },
        () => { GlobalStates.sidebarRightOpen = false; },
        () => { check("closing the sidebar forgets the config", Vpn.stored === null || !area.showVpnDialog); },
        () => { if (!GlobalStates.sidebarRightOpen || !Vpn.inspection) return false; check("a file picked while editing returns to the edit view", dialog().importView.profileName === "wg" && dialog().importView.configText.startsWith("client") && dialog().editing?.name === "wg"); click(button("Cancel")); },
        () => { check("cancel keeps the old config", row("wg")?.profile.type === "WireGuard"); click(button("Done")); },
        () => { if (dialog()) return false; click(vpnTile(), 20); },
        () => { if (!Vpn.active) return false; check("tile icon turns it on again", Vpn.active.name === "wg"); area.editMode = true; },
        () => {},
        () => { check("tile stays in edit mode", vpnTile() !== null); shoot("edit"); },
        () => {}
    ]
}

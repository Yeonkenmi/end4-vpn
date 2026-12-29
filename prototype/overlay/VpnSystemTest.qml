import QtQuick
import qs.services

// The whole path: dialog, service, helper, and a real NetworkManager. Needs the sandbox.
VpnTest {
    readonly property string key: "k".repeat(42) + "A="
    readonly property string wireguard: `[Interface]\nPrivateKey = ${key}\nAddress = 10.9.0.2/32\n[Peer]\nPublicKey = ${key}\nEndpoint = 192.0.2.1:51820\nAllowedIPs = 10.0.0.0/8\n`
    readonly property string openvpn: "client\ndev tun\nremote 192.0.2.1 1194\nauth-user-pass\n<ca>\n-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n</ca>\n"
    function save(name, config) {
        dialog().importView.configText = config;
        dialog().importView.profileName = name;
    }

    steps: [
        () => { area.Window.window.requestActivate(); check("starts empty", Vpn.problem === "" && tile.statusText === "Not set up"); click(tile, 20); },
        () => { click(button("Add VPN")); },
        () => { save("bad", openvpn + "up /tmp/x\n"); },
        () => { if (!Vpn.inspection) return false; check("a config that runs programs is refused", !button("Save").enabled && dialog().importView.problem.includes("(up)")); save("wg", wireguard); },
        () => { if (!button("Save").enabled) return false; click(button("Save")); },
        () => { if (!row("wg")) return false; check("a saved profile starts off", Vpn.active === null); check("nothing of the config stays behind", Vpn.inspection === null); click(toggle("wg")); },
        () => { if (!Vpn.active?.address) return false; check("connects and shows the address", Vpn.active.address === "10.9.0.2" && toggle("wg").checked); check("tile shows the profile", tile.statusText === "wg" && tile.toggled); click(toggle("wg")); },
        () => { if (Vpn.active) return false; check("switch turns it off", !toggle("wg").checked); click(button("Add VPN")); },
        () => { save("ovpn", openvpn); },
        () => { if (!field("Username")) return false; check("save waits for the login", !button("Save").enabled); field("Username").text = "me"; field("Password").text = "secret"; },
        () => { click(button("Save")); },
        () => { if (!row("ovpn")) return false; check("OpenVPN stays on its own network", row("ovpn").profile.splitOnly); click(toggle("ovpn")); },
        () => { if (!Vpn.failed) return false; check("a failure is explained", Vpn.failed.name === "ovpn" && Vpn.failed.error.startsWith("No network")); check("tile shows the failure", tile.statusText === "Connection failed"); check("switch goes back off", !toggle("ovpn").checked); },
        () => { rightClick(row("ovpn")); },
        () => { click(menuItem("Edit")); },
        () => { if (!Vpn.inspection) return false; check("edit shows the config exactly", dialog().importView.configText === openvpn); save("ovpn", openvpn.replace("1194", "1195")); click(find(i => i.activeColor !== undefined, dialog().importView)); },
        () => { if (!button("Save").enabled) return false; click(button("Save")); },
        () => { if (!row("ovpn") || row("ovpn").profile.splitOnly) return false; check("a new config and route are saved", Vpn.profiles.length === 2); check("nothing of the config stays behind after an edit", Vpn.inspection === null && Vpn.stored === null); rightClick(row("ovpn")); },
        () => { click(menuItem("Delete")); },
        () => { click(button("Delete")); },
        () => { if (row("ovpn")) return false; check("delete removes it", Vpn.profiles.length === 1); tile.toggleModel.mainAction(); },
        () => { if (!Vpn.active) return false; check("tile connects the last used profile", Vpn.active.name === "wg"); }
    ]
}

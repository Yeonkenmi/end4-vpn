//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.models.quickToggles
import qs.modules.ii.sidebarRight.quickToggles.androidStyle
import qs.modules.ii.sidebarRight.vpn

// Static copy of the sidebar's toggle area plus the VPN tile. Neighbouring tiles are dummies.
ShellRoot {
    id: shell
    readonly property string scene: Quickshell.env("VPN_SCENE") || "list"
    readonly property string shot: Quickshell.env("VPN_SHOT") || ""
    readonly property string test: Quickshell.env("VPN_TEST") || ""
    property bool dialogShown: !scene.startsWith("tile")

    readonly property var lab: ({ id: "lab", name: "lab-vpn", type: "OpenVPN", state: "off", address: "", error: "", splitOnly: true })
    readonly property var server: ({ id: "server", name: "my-server", type: "WireGuard", state: "off", address: "", error: "", splitOnly: false })

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        if (test === "system") return; // real data
        const labIs = extra => [Object.assign({}, lab, extra), server];
        Vpn.lastId = "lab";
        if (scene === "empty" || scene === "tile-empty") Vpn.profiles = [];
        else if (scene === "connecting" || scene === "tile-connecting") Vpn.profiles = labIs({ state: "connecting" });
        else if (scene === "error") Vpn.profiles = labIs({ state: "error", error: "Couldn't reach the server. Check your internet, then try again." });
        else if (scene === "list" || scene === "expanded" || scene === "tile-on") Vpn.profiles = labIs({ state: "on", address: "10.0.0.2" });
        else Vpn.profiles = labIs({});
        Vpn.manualTunnel = scene === "manual";
    }

    component Tile: AndroidQuickToggleButton {
        id: tile
        property int cells: 2
        property bool on: false
        property string label
        property string status
        property string symbol
        buttonIndex: 0
        buttonData: ({ type: "dummy" })
        expandedSize: cells > 1
        cellSize: cells
        baseCellWidth: panel.cellWidth
        baseCellHeight: 56
        cellSpacing: 6
        toggleModel: QuickToggleModel {
            name: tile.label
            statusText: tile.status
            icon: tile.symbol
            toggled: tile.on
            hasMenu: true
            mainAction: () => {}
        }
    }

    FloatingWindow {
        id: window
        title: "VPN prototype"
        implicitWidth: 460
        implicitHeight: 660
        color: Appearance.colors.colLayer0

        Rectangle {
            id: canvas
            width: 460; height: 660
            color: Appearance.colors.colLayer0

            Rectangle {
                id: panel
                readonly property real cellWidth: (width - 12 - 30) / 5
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                height: rows.implicitHeight + 12
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                Column {
                    id: rows
                    x: 6; y: 6
                    spacing: 6
                    ButtonGroup {
                        spacing: 6
                        Tile { label: "Internet"; status: "Wi-Fi"; symbol: "signal_wifi_4_bar"; on: true }
                        Tile { label: "Bluetooth"; status: "Not connected"; symbol: "bluetooth"; on: true }
                        Tile { cells: 1; symbol: "coffee"; on: true }
                    }
                    ButtonGroup {
                        spacing: 6
                        Tile { cells: 1; symbol: "mic"; on: true }
                        Tile { label: "Audio output"; status: "Unmuted"; symbol: "volume_up"; on: true }
                        Tile { label: "Night Light"; status: "Inactive"; symbol: "bedtime" }
                    }
                    ButtonGroup {
                        spacing: 6
                        AndroidQuickToggleButton {
                            id: vpnTile
                            buttonIndex: 0
                            buttonData: ({ type: "vpn" })
                            expandedSize: true
                            cellSize: 2
                            baseCellWidth: panel.cellWidth
                            baseCellHeight: 56
                            cellSpacing: 6
                            onOpenMenu: shell.dialogShown = true
                            toggleModel: QuickToggleModel {
                                name: Translation.tr("VPN")
                                icon: Vpn.materialSymbol
                                toggled: Vpn.active !== null
                                statusText: Vpn.active?.name ?? (Vpn.pending ? Translation.tr("Connecting...") : Vpn.failed ? Translation.tr("Connection failed") : Vpn.profiles.length === 0 ? Translation.tr("Not set up") : Translation.tr("Not connected"))
                                hasMenu: true
                                mainAction: () => {
                                    if (Vpn.profiles.length === 0) shell.dialogShown = true;
                                    else Vpn.toggleLast();
                                }
                            }
                        }
                    }
                }
            }

            Loader {
                id: dialogLoader
                anchors.fill: parent
                active: shell.dialogShown
                sourceComponent: VpnDialog {
                    onDismiss: shell.dialogShown = false
                }
                onLoaded: {
                    item.show = true;
                    item.forceActiveFocus();
                    if (shell.scene === "expanded") item.expandId = "lab";
                    if (shell.scene.startsWith("add")) {
                        item.adding = true;
                        if (shell.scene === "add-ok") {
                            item.importView.configText = "client\ndev tun\nremote vpn.example.com 1194\nauth-user-pass\n";
                            item.importView.profileName = "lab-vpn";
                        } else if (shell.scene === "add-bad") item.importView.configText = "hello";
                    }
                }
            }
        }
    }

    LazyLoader {
        active: shell.test === "ui"
        VpnUiTest {
            parent: window.contentItem
            area: canvas
            tile: vpnTile
            app: shell
        }
    }

    LazyLoader {
        active: shell.test === "system"
        VpnSystemTest {
            parent: window.contentItem
            area: canvas
            tile: vpnTile
            app: shell
        }
    }

    Timer {
        running: shell.shot !== ""
        interval: 1300
        onTriggered: canvas.grabToImage(r => {
            console.log("saved", r.saveToFile(shell.shot));
            Qt.quit();
        })
    }
}

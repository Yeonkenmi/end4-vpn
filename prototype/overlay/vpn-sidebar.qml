//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight

// end4's own right sidebar, after install.sh, in a normal window
ShellRoot {
    id: shell
    readonly property string shot: Quickshell.env("VPN_SHOT") || ""
    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        GlobalStates.sidebarRightOpen = true;
    }

    FloatingWindow {
        id: window
        title: "VPN sidebar"
        implicitWidth: 460
        implicitHeight: 880
        color: Appearance.colors.colLayer0

        SidebarRightContent {
            id: sidebar
            anchors.fill: parent
        }
    }

    VpnSidebarTest {
        parent: window.contentItem
        area: sidebar
        app: shell
        tile: null
    }
}

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell

WindowDialog {
    id: root
    backgroundHeight: 560
    property bool adding: false
    property string expandId: "" // Prototype only: expands one row for screenshots
    property alias importView: importLoader.item

    WindowDialogTitle {
        text: root.adding ? Translation.tr("Add VPN") : Translation.tr("VPN")
    }
    WindowDialogSeparator {
        visible: !Vpn.pending || root.adding
    }
    StyledIndeterminateProgressBar {
        visible: Vpn.pending !== null && !root.adding
        Layout.fillWidth: true
        Layout.topMargin: -8
        Layout.bottomMargin: -8
        Layout.leftMargin: -Appearance.rounding.large
        Layout.rightMargin: -Appearance.rounding.large
    }

    Loader {
        id: importLoader
        active: root.adding
        visible: active
        Layout.fillWidth: true
        Layout.fillHeight: true
        sourceComponent: VpnImportView {
            onDone: root.adding = false
        }
    }

    NoticeBox {
        visible: !root.adding && Vpn.manualTunnel
        Layout.fillWidth: true
        text: Translation.tr("OpenVPN is already running from a terminal. Stop it there before connecting here.")
    }

    ColumnLayout {
        visible: !root.adding && Vpn.profiles.length === 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 8
        Item { Layout.fillHeight: true }
        MaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            text: "vpn_key_off"
            iconSize: 48
            color: Appearance.colors.colOnSurfaceVariant
        }
        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Appearance.colors.colOnSurfaceVariant
            text: Translation.tr("No VPN yet. Add an OpenVPN or WireGuard config to connect.")
        }
        Item { Layout.fillHeight: true }
    }

    ListView {
        visible: !root.adding && Vpn.profiles.length > 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.topMargin: -15
        Layout.bottomMargin: -16
        Layout.leftMargin: -Appearance.rounding.large
        Layout.rightMargin: -Appearance.rounding.large
        clip: true
        model: ScriptModel {
            values: Vpn.profiles
            objectProp: "id"
        }
        delegate: VpnProfileItem {
            required property var modelData
            profile: modelData
            width: ListView.view.width
            expanded: root.expandId === modelData.id
        }
    }

    WindowDialogSeparator {
        visible: !root.adding
    }
    WindowDialogButtonRow {
        visible: !root.adding
        DialogButton {
            buttonText: Translation.tr("Add VPN")
            onClicked: root.adding = true
        }
        Item { Layout.fillWidth: true }
        DialogButton {
            buttonText: Translation.tr("Done")
            onClicked: root.dismiss()
        }
    }
}

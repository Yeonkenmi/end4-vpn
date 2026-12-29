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
    Component.onCompleted: if (Vpn.draft) adding = true
    property string expandId: "" // Opens one row from the start
    property alias importView: importLoader.item

    onShowChanged: if (show) Vpn.refresh() // openvpn in a terminal starts without NetworkManager noticing

    // Keep Tab inside the dialog instead of letting it reach the tiles behind it
    readonly property Item focusedItem: Window.activeFocusItem
    property Item lastFocused: null
    onFocusedItemChanged: Qt.callLater(keepFocusInside)

    function contains(item) {
        while (item && item !== root) item = item.parent;
        return item === root;
    }

    function tabStops(item) {
        if (!item.visible || !item.enabled) return [];
        const own = item.activeFocusOnTab ? [item] : [];
        return own.concat(...Array.from(item.children).map(tabStops));
    }

    function keepFocusInside() {
        if (!show || !focusedItem) return;
        if (contains(focusedItem)) {
            lastFocused = focusedItem;
            return;
        }
        const stops = tabStops(root);
        if (stops.length === 0) return;
        const wentBackwards = lastFocused === stops[0];
        const target = wentBackwards ? stops[stops.length - 1] : stops[0];
        target.forceActiveFocus(focusedItem.visualFocus ? Qt.TabFocusReason : Qt.OtherFocusReason);
    }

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

    NoticeBox {
        visible: !root.adding && Vpn.problem.length > 0
        Layout.fillWidth: true
        text: Vpn.problem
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
        VpnButton {
            buttonText: Translation.tr("Add VPN")
            onClicked: root.adding = true
        }
        Item { Layout.fillWidth: true }
        VpnButton {
            buttonText: Translation.tr("Done")
            onClicked: root.dismiss()
        }
    }
}

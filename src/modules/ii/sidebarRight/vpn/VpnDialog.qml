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
    property var editing: null // The profile in the form, or null for a new one
    Component.onCompleted: if (Vpn.draft) openForm(Vpn.draft.editId)
    property string confirmId: "" // The profile that is about to be deleted
    readonly property alias menu: menu
    property alias importView: importLoader.item

    onShowChanged: if (show) Vpn.refresh() // openvpn in a terminal starts without NetworkManager noticing

    // Keep Tab inside the dialog instead of letting it reach the tiles behind it
    readonly property Item focusedItem: Window.activeFocusItem
    property Item lastFocused: null
    onFocusedItemChanged: Qt.callLater(keepFocusInside)

    readonly property Item focusArea: menu.visible ? menu : root

    function contains(item) {
        while (item && item !== focusArea) item = item.parent;
        return item === focusArea;
    }

    function openForm(id) {
        editing = Vpn.profiles.find(p => p.id === id) ?? null;
        adding = true;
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
        const stops = tabStops(focusArea);
        if (stops.length === 0) return;
        const wentBackwards = lastFocused === stops[0];
        const target = wentBackwards ? stops[stops.length - 1] : stops[0];
        target.forceActiveFocus(focusedItem.visualFocus ? Qt.TabFocusReason : Qt.OtherFocusReason);
    }

    VpnMenu {
        id: menu
        parent: root
        anchors.fill: parent
        z: 1
        dialogWidth: root.backgroundWidth
        dialogHeight: root.backgroundHeight
        onEditRequested: id => root.openForm(id)
        onDeleteRequested: id => root.confirmId = id
    }

    WindowDialogTitle {
        text: root.adding ? (root.editing ? Translation.tr("Edit VPN") : Translation.tr("Add VPN")) : Translation.tr("VPN")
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
            editing: root.editing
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
            confirmingDelete: root.confirmId === modelData.id && !isOn && !isConnecting
            onMenuRequested: (x, y) => {
                root.confirmId = "";
                menu.open(modelData.id, this, x, y);
            }
            onDeleteAnswered: yes => {
                root.confirmId = "";
                if (yes) Vpn.remove(modelData.id);
            }
            // Turning it on cancels the question
            onIsConnectingChanged: if (root.confirmId === modelData.id) root.confirmId = ""
            onIsOnChanged: if (root.confirmId === modelData.id) root.confirmId = ""
        }
    }

    WindowDialogSeparator {
        visible: !root.adding
    }
    WindowDialogButtonRow {
        visible: !root.adding
        VpnButton {
            buttonText: Translation.tr("Add VPN")
            onClicked: root.openForm("")
        }
        Item { Layout.fillWidth: true }
        VpnButton {
            buttonText: Translation.tr("Done")
            onClicked: root.dismiss()
        }
    }
}

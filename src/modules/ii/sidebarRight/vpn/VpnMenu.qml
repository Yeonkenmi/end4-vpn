import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/** Menu for one profile. Covers the whole dialog, so a click next to the menu closes it. */
Item {
    id: root
    objectName: "vpnMenu"
    required property real dialogWidth
    required property real dialogHeight
    property string profileId: ""
    property Item row: null
    // The profile can change or disappear while the menu is open
    readonly property var profile: Vpn.profiles.find(p => p.id === profileId) ?? null
    readonly property bool isOff: profile?.state === "off" || profile?.state === "error"

    signal editRequested(string id)
    signal deleteRequested(string id)

    visible: profile !== null

    function open(id, item, x, y) {
        row = item;
        const at = item.mapToItem(root.parent, x, y);
        const left = (root.width - dialogWidth) / 2 + 8, top = (root.height - dialogHeight) / 2 + 8;
        profileId = id;
        box.x = Math.max(left, Math.min(at.x, left + dialogWidth - 16 - box.width));
        box.y = Math.max(top, Math.min(at.y, top + dialogHeight - 16 - box.implicitHeight));
        root.forceActiveFocus();
    }
    function close() {
        profileId = "";
        row?.forceActiveFocus();
    }
    function choose(request) {
        const id = profileId;
        close();
        request(id);
    }

    component Entry: MenuButton {
        id: entry
        property string symbol
        property color colText: Appearance.m3colors.m3onSurface
        Layout.fillWidth: true
        enabled: root.isOff
        contentItem: RowLayout {
            anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
            spacing: 10
            MaterialSymbol {
                text: entry.symbol
                iconSize: Appearance.font.pixelSize.larger
                color: entry.colText
            }
            StyledText {
                Layout.fillWidth: true
                text: entry.buttonText
                font.pixelSize: Appearance.font.pixelSize.small
                color: entry.colText
            }
        }
        VpnFocusRing {
            anchors.leftMargin: 4
            anchors.rightMargin: 4
            radius: Appearance.rounding.small
        }
    }

    Keys.onEscapePressed: close()

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onPressed: root.close()
        onWheel: root.close()
    }

    StyledRectangularShadow {
        target: box
    }
    Rectangle {
        id: box
        objectName: "vpnMenuBox"
        width: 200
        implicitHeight: items.implicitHeight + 16
        height: implicitHeight
        radius: Appearance.rounding.small
        color: Appearance.m3colors.m3surfaceContainerHighest

        MouseArea { // Clicks between the items don't close the menu
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
        }

        ColumnLayout {
            id: items
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 8 }
            spacing: 0

            Entry {
                buttonText: Translation.tr("Edit")
                symbol: "edit"
                onClicked: root.choose(root.editRequested)
            }
            Entry {
                buttonText: Translation.tr("Delete")
                symbol: "delete"
                colText: Appearance.colors.colError
                onClicked: root.choose(root.deleteRequested)
            }

            StyledText {
                visible: !root.isOff
                Layout.fillWidth: true
                Layout.margins: 8
                Layout.leftMargin: 14
                Layout.topMargin: 2
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnSurfaceVariant
                text: Translation.tr("Turn this VPN off first")
            }
        }
    }
}

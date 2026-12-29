import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

DialogListItem {
    id: root
    required property var profile
    property bool expanded: false
    property bool confirmingDelete: false
    readonly property bool isOn: profile.state === "on"
    readonly property bool isConnecting: profile.state === "connecting"
    readonly property bool isError: profile.state === "error"

    onClicked: expanded = !expanded
    onExpandedChanged: confirmingDelete = false

    VpnFocusRing {
        anchors.margins: 4
        radius: Appearance.rounding.small
    }

    contentItem: ColumnLayout {
        anchors {
            fill: parent
            topMargin: root.verticalPadding
            bottomMargin: root.verticalPadding
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
        }
        spacing: 0

        RowLayout {
            spacing: 10

            MaterialSymbol {
                iconSize: Appearance.font.pixelSize.larger
                text: root.isError ? "error" : "vpn_key"
                fill: root.isOn ? 1 : 0
                color: root.isError ? Appearance.colors.colError : root.isOn ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    Layout.fillWidth: true
                    color: Appearance.colors.colOnSurfaceVariant
                    elide: Text.ElideRight
                    text: root.profile.name
                    textFormat: Text.PlainText
                }
                StyledText {
                    Layout.fillWidth: true
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: root.isError ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
                    wrapMode: root.isError ? Text.Wrap : Text.NoWrap
                    elide: root.isError ? Text.ElideNone : Text.ElideRight
                    textFormat: Text.PlainText
                    text: root.isError ? root.profile.error
                        : root.isConnecting ? Translation.tr("Connecting...")
                        : root.isOn && root.profile.address ? `${root.profile.type} • ${root.profile.address}`
                        : root.profile.type
                }
            }

            VpnSwitch {
                checked: root.isOn || root.isConnecting
                Accessible.name: Translation.tr("Connect %1").arg(root.profile.name)
                onToggled: {
                    if (checked) Vpn.connect(root.profile.id);
                    else Vpn.disconnect(root.profile.id);
                }
            }
        }

        RowLayout {
            // WireGuard configs already say which addresses go through the VPN
            visible: root.expanded && !root.confirmingDelete && root.profile.type === "OpenVPN"
            Layout.topMargin: 12
            spacing: 10
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnSurfaceVariant
                text: Translation.tr("Only use for the VPN's own network")
            }
            VpnSwitch {
                checked: root.profile.splitOnly
                Accessible.name: Translation.tr("Only use for the VPN's own network")
                onToggled: Vpn.setSplitOnly(root.profile.id, checked)
            }
        }

        RowLayout {
            visible: root.expanded
            Layout.topMargin: 8
            StyledText {
                Layout.fillWidth: true
                visible: root.confirmingDelete
                wrapMode: Text.Wrap
                color: Appearance.colors.colOnSurfaceVariant
                text: Translation.tr("Delete this profile?")
            }
            Item {
                Layout.fillWidth: true
                visible: !root.confirmingDelete
            }
            VpnButton {
                visible: root.confirmingDelete
                buttonText: Translation.tr("Cancel")
                onClicked: root.confirmingDelete = false
            }
            VpnButton {
                buttonText: Translation.tr("Delete")
                colEnabled: Appearance.colors.colError
                onClicked: {
                    if (root.confirmingDelete) Vpn.remove(root.profile.id);
                    else root.confirmingDelete = true;
                }
            }
        }
    }
}

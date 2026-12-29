import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ColumnLayout {
    id: root
    signal done()
    property alias configText: configField.text
    property alias profileName: nameField.text
    readonly property var detected: Vpn.detect(configField.text)
    readonly property bool unreadable: configField.text.trim().length > 0 && !detected
    spacing: 12

    // Follow the shell's theme, not the system one, so the outline stays visible
    component Field: MaterialTextField {
        Layout.fillWidth: true
        Material.theme: Appearance.m3colors.darkmode ? Material.Dark : Material.Light
    }

    RowLayout {
        Layout.fillWidth: true
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Appearance.colors.colOnSurfaceVariant
            text: Translation.tr("Paste a config")
        }
        DialogButton {
            buttonText: Translation.tr("Choose file")
            onClicked: configField.text = "[Interface]\nPrivateKey = EXAMPLE\n" // Prototype: stands in for the file picker
        }
    }

    ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 90
        clip: true
        MaterialTextArea {
            id: configField
            placeholderText: text.length > 0 ? "" : Translation.tr(".ovpn or WireGuard .conf")
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: TextEdit.WrapAnywhere
            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
            KeyNavigation.priority: KeyNavigation.BeforeItem
            KeyNavigation.tab: nameField
        }
    }

    RowLayout {
        visible: root.detected !== null || root.unreadable
        spacing: 6
        MaterialSymbol {
            text: root.unreadable ? "error" : "check_circle"
            iconSize: Appearance.font.pixelSize.larger
            color: root.unreadable ? Appearance.colors.colError : Appearance.colors.colPrimary
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: root.unreadable ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
            text: root.unreadable ? Translation.tr("Not an OpenVPN or WireGuard config") : Translation.tr("%1 config detected").arg(root.detected?.type ?? "")
        }
    }

    Field {
        id: nameField
        placeholderText: Translation.tr("Profile name")
    }

    Field {
        id: userField
        visible: root.detected?.needsLogin ?? false
        placeholderText: Translation.tr("Username")
    }

    Field {
        id: passwordField
        visible: root.detected?.needsLogin ?? false
        placeholderText: Translation.tr("Password")
        echoMode: TextInput.Password
        inputMethodHints: Qt.ImhSensitiveData
    }

    WindowDialogButtonRow {
        Item { Layout.fillWidth: true }
        DialogButton {
            buttonText: Translation.tr("Cancel")
            onClicked: root.done()
        }
        DialogButton {
            buttonText: Translation.tr("Save")
            enabled: root.detected !== null && nameField.text.trim().length > 0
                && (!root.detected.needsLogin || (userField.text.length > 0 && passwordField.text.length > 0))
            onClicked: {
                Vpn.add(nameField.text.trim(), root.detected);
                root.done();
            }
        }
    }
}

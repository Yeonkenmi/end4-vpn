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
    readonly property var detected: Vpn.inspection?.ok ? Vpn.inspection : null
    readonly property string problem: Vpn.saveError || (Vpn.inspection && !detected ? Vpn.explain(Vpn.inspection) : "")
    readonly property bool needsLogin: detected?.needs_login ?? false
    spacing: 12

    // The config holds a private key, so nothing of it stays behind
    Component.onCompleted: {
        Vpn.inspect("");
        takeDraft();
    }
    Component.onDestruction: Vpn.inspect("")

    Connections {
        target: Vpn
        function onSaved() { root.done(); }
        function onDraftChanged() { root.takeDraft(); }
    }

    function takeDraft() {
        if (!Vpn.draft) return;
        const { name, text } = Vpn.draft;
        Vpn.draft = null;
        configField.text = text;
        if (nameField.text.trim().length === 0) nameField.text = name;
    }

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
        VpnButton {
            buttonText: Translation.tr("Choose file")
            onClicked: Vpn.pickFile()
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
            onTextChanged: Vpn.inspect(text)
            KeyNavigation.priority: KeyNavigation.BeforeItem
            KeyNavigation.tab: nameField
        }
    }

    RowLayout {
        visible: root.detected !== null || root.problem.length > 0
        spacing: 6
        MaterialSymbol {
            text: root.problem ? "error" : "check_circle"
            iconSize: Appearance.font.pixelSize.larger
            color: root.problem ? Appearance.colors.colError : Appearance.colors.colPrimary
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: root.problem ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
            text: root.problem || Translation.tr("%1 config detected").arg(root.detected?.type === "openvpn" ? "OpenVPN" : "WireGuard")
        }
    }

    Field {
        id: nameField
        placeholderText: Translation.tr("Profile name")
    }

    Field {
        id: userField
        visible: root.needsLogin
        placeholderText: Translation.tr("Username")
    }

    Field {
        id: passwordField
        visible: root.needsLogin
        placeholderText: Translation.tr("Password")
        echoMode: TextInput.Password
        inputMethodHints: Qt.ImhSensitiveData
    }

    WindowDialogButtonRow {
        Item { Layout.fillWidth: true }
        VpnButton {
            buttonText: Translation.tr("Cancel")
            onClicked: root.done()
        }
        VpnButton {
            buttonText: Translation.tr("Save")
            enabled: root.detected !== null && !Vpn.saving && nameField.text.trim().length > 0
                && (!root.needsLogin || (userField.text.length > 0 && passwordField.text.length > 0))
            onClicked: Vpn.add(nameField.text.trim(), configField.text, root.needsLogin ? userField.text : "", root.needsLogin ? passwordField.text : "")
        }
    }
}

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
    property var editing: null // The profile to change, or null to add one
    property alias configText: configField.text
    property alias profileName: nameField.text
    readonly property var detected: Vpn.inspection?.ok ? Vpn.inspection : null
    readonly property string problem: Vpn.saveError || (Vpn.inspection && !detected ? Vpn.explain(Vpn.inspection) : "")
    readonly property bool needsLogin: detected?.needs_login ?? false
    readonly property bool loaded: editing === null || Vpn.stored !== null
    readonly property bool unchanged: editing !== null && loaded && configField.text === Vpn.stored.text
    readonly property bool isOpenVpn: detected ? detected.type === "openvpn" : editing?.type === "OpenVPN"
    property bool splitOnly: true
    spacing: 12

    // The config holds a private key, so nothing of it stays behind
    Component.onCompleted: {
        Vpn.inspect("");
        Vpn.stored = null;
        if (editing) {
            nameField.text = editing.name;
            splitOnly = editing.splitOnly;
            Vpn.openConfig(editing.id);
        }
        takeDraft();
    }
    Component.onDestruction: {
        Vpn.inspect("");
        Vpn.stored = null;
    }

    Connections {
        target: Vpn
        function onSaved() { root.done(); }
        function onDraftChanged() { root.takeDraft(); }
        function onStoredChanged() {
            // Unless a file was picked in the meantime
            if (Vpn.stored && configField.text.length === 0) configField.text = Vpn.stored.text;
        }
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
            text: root.editing && Vpn.stored?.text === "" ? Translation.tr("The config of this VPN can't be shown. Paste one to replace it.")
                : root.editing ? Translation.tr("Config") : Translation.tr("Paste a config")
        }
        VpnButton {
            buttonText: Translation.tr("Choose file")
            onClicked: Vpn.pickFile(root.editing?.id ?? "")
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

    RowLayout {
        visible: root.needsLogin
        spacing: 8
        Field {
            id: userField
            placeholderText: Translation.tr("Username")
        }
        Field {
            id: passwordField
            placeholderText: Translation.tr("Password")
            echoMode: TextInput.Password
            inputMethodHints: Qt.ImhSensitiveData
        }
    }
    StyledText {
        visible: root.needsLogin && root.editing !== null
        Layout.fillWidth: true
        Layout.topMargin: -6
        wrapMode: Text.Wrap
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colOnSurfaceVariant
        text: Translation.tr("Leave both empty to keep the saved login")
    }

    RowLayout {
        // WireGuard configs already say which addresses go through the VPN
        visible: root.editing !== null && root.isOpenVpn
        spacing: 10
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colOnSurfaceVariant
            text: Translation.tr("Only use for the VPN's own network")
        }
        VpnSwitch {
            checked: root.splitOnly
            Accessible.name: Translation.tr("Only use for the VPN's own network")
            onToggled: root.splitOnly = checked
        }
    }

    WindowDialogButtonRow {
        Item { Layout.fillWidth: true }
        VpnButton {
            buttonText: Translation.tr("Cancel")
            onClicked: root.done()
        }
        VpnButton {
            buttonText: Translation.tr("Save")
            readonly property bool hasLogin: userField.text.length > 0 && passwordField.text.length > 0
            readonly property bool keepsLogin: root.editing !== null && userField.text.length === 0 && passwordField.text.length === 0
            enabled: root.loaded && !Vpn.saving && (root.detected !== null || (root.unchanged && configField.text.length === 0))
                && nameField.text.trim().length > 0 && (!root.needsLogin || hasLogin || keepsLogin)
            onClicked: {
                const name = nameField.text.trim();
                const user = root.needsLogin ? userField.text : "", password = root.needsLogin ? passwordField.text : "";
                if (root.editing) Vpn.edit(root.editing.id, name, root.unchanged ? "" : configField.text, user, password, root.splitOnly);
                else Vpn.add(name, configField.text, user, password);
            }
        }
    }
}

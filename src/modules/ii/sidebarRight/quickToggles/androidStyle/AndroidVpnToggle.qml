import QtQuick
import qs.modules.common.models.quickToggles

AndroidQuickToggleButton {
    id: root

    toggleModel: VpnToggle {
        onSetupNeeded: root.openMenu()
    }
}

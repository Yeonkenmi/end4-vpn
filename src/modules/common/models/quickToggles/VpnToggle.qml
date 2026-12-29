import QtQuick
import qs.services

QuickToggleModel {
    signal setupNeeded()

    name: Translation.tr("VPN")
    icon: Vpn.materialSymbol
    toggled: Vpn.active !== null
    statusText: Vpn.active?.name ?? (Vpn.pending ? Translation.tr("Connecting...")
        : Vpn.failed ? Translation.tr("Connection failed")
        : Vpn.profiles.length === 0 ? Translation.tr("Not set up")
        : Translation.tr("Not connected"))
    tooltipText: Translation.tr("%1 | Right-click to configure").arg(Vpn.active?.name ?? Translation.tr("VPN"))
    hasMenu: true
    mainAction: () => {
        if (Vpn.profiles.length === 0) setupNeeded();
        else Vpn.toggleLast();
    }
}

import qs.modules.common
import QtQuick

/** Outline for the control that has keyboard focus. end4's dialog widgets have none of their own. */
Rectangle {
    objectName: "focusRing"
    visible: parent?.visualFocus ?? false
    anchors.fill: parent
    z: 1
    color: "transparent"
    radius: Appearance.rounding.full
    border.width: 2
    border.color: Appearance.colors.colSecondary
}

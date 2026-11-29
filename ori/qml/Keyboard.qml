import QtQuick
import QtQuick.VirtualKeyboard
import "."

// On-screen keyboard that slides up whenever a text box is focused
// (signing in to Netflix, searching YouTube...).
InputPanel {
    id: panel
    y: Qt.inputMethod.visible ? parent.parent.height - height : parent.parent.height
    Behavior on y { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
}

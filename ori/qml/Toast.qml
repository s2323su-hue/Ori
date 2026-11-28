import QtQuick
import "."

Item {
    id: toast
    property string text: ""
    property bool shown: false
    width: label.implicitWidth + 56; height: 60
    opacity: shown ? 1 : 0
    y: shown ? 22 : 0
    visible: opacity > 0
    z: 49
    Behavior on opacity { NumberAnimation { duration: 220 } }

    function show(t) { text = t; shown = true; hide.restart() }
    Timer { id: hide; interval: 1800; onTriggered: toast.shown = false }

    Glass { anchors.fill: parent; radius: height / 2 }
    Text {
        id: label
        anchors.centerIn: parent
        text: toast.text
        font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.ink
    }
}

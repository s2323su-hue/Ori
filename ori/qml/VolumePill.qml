import QtQuick
import "."

// Appears at the top when the volume knob turns, then slips away.
Item {
    id: pill
    width: 420; height: 64
    property bool shown: false
    opacity: shown ? 1 : 0
    scale: shown ? 1 : 0.9
    visible: opacity > 0
    z: 50
    Behavior on opacity { NumberAnimation { duration: 220 } }
    Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }

    Connections { target: ori; function onVolumeTouched() { pill.shown = true; hide.restart() } }
    Timer { id: hide; interval: 1400; onTriggered: pill.shown = false }

    Glass { anchors.fill: parent; radius: height / 2 }
    Text {
        x: 26; anchors.verticalCenter: parent.verticalCenter
        text: ori.muted ? "Muted" : "Volume"
        font.family: Theme.uiFont; font.pixelSize: 19; font.weight: Font.Bold; color: Theme.ink
    }
    Rectangle {
        x: 124; anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 200; height: 10; radius: 5; color: Theme.track
        Rectangle {
            width: parent.width * (ori.muted ? 0 : Math.min(1, ori.volume / ori.volumeMax)); height: parent.height; radius: 5; color: Theme.ink
            Behavior on width { NumberAnimation { duration: 120 } }
        }
    }
    Text {
        anchors.right: parent.right; anchors.rightMargin: 24; anchors.verticalCenter: parent.verticalCenter
        text: ori.volume
        font.family: Theme.uiFont; font.pixelSize: 19; font.weight: Font.Bold; color: Theme.muted
    }
}

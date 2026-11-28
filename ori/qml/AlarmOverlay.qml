import QtQuick
import "."

// Full-screen alarm / timer alert. Any knob press snoozes (1, 2) or stops (3).
Item {
    id: root
    readonly property bool shown: ori.ringing.kind !== undefined
    visible: opacity > 0
    opacity: shown ? 1 : 0
    z: 80
    Behavior on opacity { NumberAnimation { duration: 300 } }
    property date now: new Date()
    Timer { interval: 1000; running: root.shown; repeat: true; onTriggered: root.now = new Date() }

    Rectangle { anchors.fill: parent; color: Theme.bg }
    MouseArea { anchors.fill: parent }   // block the page underneath

    // Soft pulsing halo.
    Rectangle {
        anchors.centerIn: parent; anchors.verticalCenterOffset: -60
        width: 620; height: 620; radius: 310
        color: Theme.accent; opacity: 0.12
        SequentialAnimation on scale {
            running: root.shown; loops: Animation.Infinite
            NumberAnimation { to: 1.15; duration: 900; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0.92; duration: 900; easing.type: Easing.InOutSine }
        }
    }

    Column {
        anchors.centerIn: parent; anchors.verticalCenterOffset: -60
        spacing: 6
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatTime(root.now, "hh:mm")
            font.family: Theme.clockFont; font.pixelSize: 220; font.weight: Font.Black; color: Theme.ink
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: ori.ringing.label || (ori.ringing.kind === "timer" ? "Timer done" : "Alarm")
            font.family: Theme.serifFont; font.italic: true; font.pixelSize: 54; color: Theme.accent
        }
    }
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 90
        spacing: 26
        Pill { text: "Snooze 9 min"; height: 96; width: 300; fontSize: 26; visible: ori.ringing.kind === "alarm"; onClicked: ori.run("alarm.snooze", {}) }
        Pill { text: "Stop"; height: 96; width: 300; fontSize: 26; on: true; onClicked: ori.run("alarm.dismiss", {}) }
    }
}

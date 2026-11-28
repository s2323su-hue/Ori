import QtQuick
import "."

// Opened by holding knobs 1 and 2 together for 3 seconds.
Item {
    id: root
    property bool open: false
    visible: opacity > 0
    opacity: open ? 1 : 0
    z: 90
    Behavior on opacity { NumberAnimation { duration: 220 } }

    Rectangle { anchors.fill: parent; color: Theme.dark ? Qt.rgba(0, 0, 0, 0.7) : Qt.rgba(0.96, 0.95, 0.93, 0.75) }
    MouseArea { anchors.fill: parent; onClicked: root.open = false }

    Column {
        anchors.centerIn: parent
        spacing: 18
        scale: root.open ? 1 : 0.92
        Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }
        Pill { width: 420; height: 84; text: "Restart Ori"; fontSize: 24; onClicked: { root.open = false; ori.run("system.restart", {}) } }
        Pill { width: 420; height: 84; text: "Reboot"; fontSize: 24; onClicked: { root.open = false; ori.run("system.reboot", {}) } }
        Pill { width: 420; height: 84; text: "Shut down"; fontSize: 24; onClicked: { root.open = false; ori.run("system.shutdown", {}) } }
        Pill { width: 420; height: 84; text: "Cancel"; fontSize: 24; on: true; onClicked: root.open = false }
    }
}

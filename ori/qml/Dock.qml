import QtQuick
import "."

// Segmented glass dock. The highlight slides between tabs.
Item {
    id: dock
    property var pages: []
    readonly property var labels: ({ clock: "Clock", music: "Music", lyrics: "Lyrics", rooms: "Rooms", watch: "Watch", calendar: "Calendar", tasks: "Tasks", buses: "Buses", alarms: "Alarms", focus: "Focus" })
    signal picked(string name)
    width: row.width + 16
    height: 68

    Glass { anchors.fill: parent; radius: height / 2 }

    Rectangle {
        id: highlight
        property Item target: rep.count > 0 ? rep.itemAt(Math.max(0, dock.pages.indexOf(ori.page))) : null
        x: target ? row.x + target.x : 0
        width: target ? target.width : 0
        y: 8
        height: parent.height - 16
        radius: height / 2
        color: Theme.dark ? Qt.rgba(1, 1, 1, 0.16) : "#ffffff"
        border.width: Theme.dark ? 0 : 1
        border.color: Qt.rgba(0, 0, 0, 0.04)
        Behavior on x { NumberAnimation { duration: 360; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
        Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    }

    Row {
        id: row
        x: 8
        anchors.verticalCenter: parent.verticalCenter
        Repeater {
            id: rep
            model: dock.pages
            delegate: Item {
                required property string modelData
                width: label.implicitWidth + 42
                height: 52
                Text {
                    id: label
                    anchors.centerIn: parent
                    text: dock.labels[modelData] || modelData
                    font.family: Theme.uiFont
                    font.pixelSize: 21
                    font.weight: ori.page === modelData ? Font.Bold : Font.Medium
                    color: ori.page === modelData ? Theme.ink : Theme.muted
                }
                MouseArea { anchors.fill: parent; onClicked: dock.picked(modelData) }
            }
        }
    }
}

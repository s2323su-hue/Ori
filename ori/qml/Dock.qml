import QtQuick
import "."

// Segmented glass dock. The highlight slides between tabs.
Item {
    id: dock
    property var pages: []
    readonly property var labels: ({ clock: "Clock", music: "Music", lyrics: "Lyrics", rooms: "Rooms", watch: "Watch", calendar: "Calendar", tasks: "Tasks", buses: "Buses", alarms: "Alarms", focus: "Focus", wardrobe: "Wardrobe" })
    signal picked(string name)
    signal appsTapped()
    readonly property bool tight: pages.length > 10       // keeps the dock inside the screen
    width: row.width + 16 + appsBtn.width + 6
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

    // App view button (a little grid of dots).
    Item {
        id: appsBtn
        x: 8; width: 52; height: 52
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            anchors.fill: parent; radius: 26
            color: appsMa.pressed ? (Theme.dark ? Qt.rgba(1, 1, 1, 0.2) : Qt.rgba(0, 0, 0, 0.08)) : "transparent"
        }
        Grid {
            anchors.centerIn: parent; columns: 3; spacing: 4
            Repeater { model: 9; Rectangle { width: 5; height: 5; radius: 2.5; color: Theme.ink; opacity: 0.8 } }
        }
        MouseArea { id: appsMa; anchors.fill: parent; onClicked: dock.appsTapped() }
    }

    Row {
        id: row
        x: appsBtn.x + appsBtn.width + 6
        anchors.verticalCenter: parent.verticalCenter
        Repeater {
            id: rep
            model: dock.pages
            delegate: Item {
                required property string modelData
                width: label.implicitWidth + (dock.tight ? 26 : 42)
                height: 52
                Text {
                    id: label
                    anchors.centerIn: parent
                    text: dock.labels[modelData] || modelData
                    font.family: Theme.uiFont
                    font.pixelSize: dock.tight ? 19 : 21
                    font.weight: ori.page === modelData ? Font.Bold : Font.Medium
                    color: ori.page === modelData ? Theme.ink : Theme.muted
                }
                MouseArea { anchors.fill: parent; onClicked: dock.picked(modelData) }
            }
        }
    }
}

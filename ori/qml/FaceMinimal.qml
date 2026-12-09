import QtQuick
import "."

// Minimal clock face: one line of time, light and calm, with the full date under it.
Item {
    id: f
    property date now: new Date()
    property real sz: 480
    readonly property var cf: ori.clockFace || ({})
    readonly property bool h24: cf.h24 !== false
    readonly property string time: (h24 ? Qt.formatTime(now, "hh") : String(now.getHours() % 12 || 12))
                                    + ":" + Qt.formatTime(now, "mm")
    readonly property int weight: Theme.clockFont === "Inter" || Theme.clockFont === "Nunito" ? Font.Light
                                : Theme.clockFont === "Fredoka" ? Font.Medium : Font.Normal

    Column {
        anchors.centerIn: parent
        spacing: 6

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14
            Text {
                id: big
                text: f.time
                font.family: Theme.clockFont; font.pixelSize: f.sz * 0.5; font.weight: f.weight
                font.letterSpacing: Theme.clockFont === "Anton" ? 4 : -2
                color: f.cf.colour === "mono" ? Theme.ink : Theme.accent
                Behavior on color { ColorAnimation { duration: 700 } }
            }
            Column {
                anchors.bottom: big.bottom; anchors.bottomMargin: f.sz * 0.09
                spacing: 2
                Text {
                    visible: !f.h24
                    text: f.now.getHours() < 12 ? "AM" : "PM"
                    font.family: Theme.uiFont; font.pixelSize: f.sz * 0.06; font.weight: Font.Bold; font.letterSpacing: 2
                    color: Theme.muted
                }
                Text {
                    visible: f.cf.seconds === true
                    text: Qt.formatTime(f.now, "ss")
                    font.family: Theme.clockFont; font.pixelSize: f.sz * 0.1; font.weight: f.weight
                    color: Theme.muted
                }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: f.cf.date !== false
            text: Qt.formatDate(f.now, "dddd, d MMMM")
            font.family: Theme.uiFont; font.pixelSize: 34; font.weight: Font.Medium
            color: Theme.muted
        }
    }
}

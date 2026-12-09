import QtQuick
import "."

// Stacked clock face: hours above minutes, very big, one colour per digit (like StandBy's).
Item {
    id: f
    property date now: new Date()
    property real sz: 480
    readonly property var cf: ori.clockFace || ({})
    readonly property bool mono: cf.colour === "mono"
    readonly property bool motion: cf.motion !== false
    readonly property string hh: cf.h24 !== false ? Qt.formatTime(now, "hh") : String(now.getHours() % 12 || 12)
    readonly property string mm: Qt.formatTime(now, "mm")
    readonly property real fs: sz * 0.56
    readonly property int weight: Theme.clockFont === "Fredoka" ? Font.Bold
                                : (Theme.clockFont === "Nunito" || Theme.clockFont === "Inter") ? Font.Black : Font.Normal

    Column {
        anchors.centerIn: parent
        spacing: 0

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            Repeater {
                model: f.hh.length
                Text {
                    id: hd
                    required property int index
                    text: f.hh[index]
                    height: f.fs * 0.8
                    verticalAlignment: Text.AlignVCenter
                    font.family: Theme.clockFont; font.pixelSize: f.fs; font.weight: f.weight
                    color: f.mono ? Theme.digits[0] : Theme.digits[(f.hh.length === 1 ? 1 : index) % 4]
                    Behavior on color { ColorAnimation { duration: 700 } }
                    onTextChanged: if (f.motion) hdPop.restart()
                    NumberAnimation { id: hdPop; target: hd; property: "scale"; from: 0.7; to: 1; duration: 600; easing.type: Easing.OutBack; easing.overshoot: 2 }
                }
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            Repeater {
                model: 2
                Text {
                    id: md
                    required property int index
                    text: f.mm[index]
                    height: f.fs * 0.8
                    verticalAlignment: Text.AlignVCenter
                    font.family: Theme.clockFont; font.pixelSize: f.fs; font.weight: f.weight
                    color: f.mono ? Theme.digits[0] : Theme.digits[2 + index]
                    Behavior on color { ColorAnimation { duration: 700 } }
                    onTextChanged: if (f.motion) mdPop.restart()
                    NumberAnimation { id: mdPop; target: md; property: "scale"; from: 0.7; to: 1; duration: 600; easing.type: Easing.OutBack; easing.overshoot: 2 }
                }
            }
            Text {
                visible: f.cf.seconds === true
                text: Qt.formatTime(f.now, "ss")
                y: f.fs * 0.8 - height - f.fs * 0.06
                leftPadding: f.fs * 0.06
                font.family: Theme.clockFont; font.pixelSize: f.fs * 0.26; font.weight: f.weight
                color: Theme.muted
            }
        }
    }
    Text {
        visible: f.cf.h24 === false
        anchors.right: parent.right; anchors.rightMargin: 70
        anchors.verticalCenter: parent.verticalCenter
        text: f.now.getHours() < 12 ? "AM" : "PM"
        font.family: Theme.uiFont; font.pixelSize: 28; font.weight: Font.Bold; font.letterSpacing: 2
        color: Theme.muted
    }
}

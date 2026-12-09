import QtQuick
import "."

// Analogue clock face: a glass dial, palette-coloured hands, a date window at 3 o'clock.
Item {
    id: f
    property date now: new Date()
    property real sz: 480
    readonly property var cf: ori.clockFace || ({})
    readonly property bool mono: cf.colour === "mono"
    readonly property real r: sz * 0.5
    // Angles grow all day (no jump back at the top of each minute), so the hands can glide.
    readonly property real daySec: now.getHours() * 3600 + now.getMinutes() * 60 + now.getSeconds()
    readonly property real hourAngle: daySec / 120          // 30° per hour
    readonly property real minuteAngle: daySec / 10         // 6° per minute
    readonly property real secondAngle: daySec * 6

    Item {
        id: dial
        anchors.centerIn: parent
        width: f.r * 2; height: f.r * 2

        Glass { anchors.fill: parent; radius: width / 2 }

        // minute and hour ticks
        Repeater {
            model: 60
            Rectangle {
                id: tick
                required property int index
                readonly property bool major: index % 5 === 0
                width: major ? 6 : 2.5
                height: major ? f.r * 0.08 : f.r * 0.035
                radius: width / 2
                x: dial.width / 2 - width / 2
                y: f.r * 0.05
                color: major ? Theme.ink : Theme.muted
                opacity: major ? 0.85 : 0.45
                transform: Rotation { origin.x: tick.width / 2; origin.y: f.r - tick.y; angle: tick.index * 6 }
            }
        }

        // 12, 3, 6, 9 in the clock font and palette
        Repeater {
            model: [12, 3, 6, 9]
            Text {
                required property int index
                required property int modelData
                readonly property real a: index * Math.PI / 2
                text: modelData
                visible: !(modelData === 3 && f.cf.date !== false)   // the date window sits there
                font.family: Theme.clockFont; font.pixelSize: f.r * 0.2
                font.weight: Theme.clockFont === "Fredoka" ? Font.Bold : Font.Black
                color: f.mono ? Theme.ink : Theme.digits[index]
                x: f.r + Math.sin(a) * f.r * 0.68 - width / 2
                y: f.r - Math.cos(a) * f.r * 0.68 - height / 2
            }
        }

        // date window
        Rectangle {
            visible: f.cf.date !== false
            x: f.r + f.r * 0.5; anchors.verticalCenter: parent.verticalCenter
            width: dateText.implicitWidth + 24; height: f.r * 0.15; radius: height / 2
            color: Theme.dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.06)
            Text {
                id: dateText
                anchors.centerIn: parent
                text: Qt.formatDate(f.now, "ddd d").toUpperCase()
                font.family: Theme.uiFont; font.pixelSize: f.r * 0.075; font.weight: Font.Bold; font.letterSpacing: 1
                color: Theme.ink
            }
        }

        // hands: each sits in a dial-sized layer that turns around the centre
        Item {
            anchors.fill: parent
            rotation: f.hourAngle
            Behavior on rotation { enabled: f.cf.motion !== false; NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            Rectangle {
                width: f.r * 0.075; height: f.r * 0.5; radius: width / 2
                x: f.r - width / 2; y: f.r - height + width / 2
                color: f.mono ? Theme.ink : Theme.digits[0]
                antialiasing: true
            }
        }
        Item {
            anchors.fill: parent
            rotation: f.minuteAngle
            Behavior on rotation { enabled: f.cf.motion !== false; NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            Rectangle {
                width: f.r * 0.05; height: f.r * 0.78; radius: width / 2
                x: f.r - width / 2; y: f.r - height + width / 2
                color: f.mono ? Theme.ink : Theme.digits[2]
                antialiasing: true
            }
        }
        Item {
            anchors.fill: parent
            visible: f.cf.seconds === true
            rotation: f.secondAngle
            Behavior on rotation { enabled: f.cf.motion !== false; NumberAnimation { duration: 250; easing.type: Easing.OutBack; easing.overshoot: 2.5 } }
            Rectangle {
                width: 3; height: f.r * 0.9; radius: 1.5
                x: f.r - width / 2; y: f.r - f.r * 0.78
                color: Theme.red ? Theme.ink : "#ff9f0a"
                antialiasing: true
            }
        }
        Rectangle {
            width: f.r * 0.09; height: width; radius: width / 2
            anchors.centerIn: parent
            color: Theme.ink
            border.width: 3; border.color: f.mono ? Theme.ink : Theme.digits[1]
        }
    }
}

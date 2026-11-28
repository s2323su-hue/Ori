import QtQuick
import "."

// StandBy-style clock: huge rounded digits that overlap, one colour each.
Item {
    id: page
    property date now: new Date()
    readonly property string hh: Qt.formatTime(now, "hh")
    readonly property string mm: Qt.formatTime(now, "mm")

    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: page.now = new Date() }

    // knob 2: turn = palette, press = light/dark
    function knob(kind, dir) {
        if (kind === "turn") cyclePalette(dir)
        else if (kind === "press") ori.run("ui.theme", { mode: "toggle" })
    }
    function cyclePalette(dir) {
        var names = Theme.paletteNames
        var i = (names.indexOf(ori.palette) + dir + names.length) % names.length
        ori.run("ui.palette", { name: names[i] })
    }

    // Top line: date left, weather right.
    Text {
        x: 56; y: 40
        text: Qt.formatDate(page.now, "ddd d MMM").toUpperCase()
        font.family: Theme.uiFont; font.pixelSize: 26; font.weight: Font.Bold; font.letterSpacing: 2
        color: Theme.muted
    }
    Row {
        anchors.right: parent.right; anchors.rightMargin: 56; y: 36
        spacing: 10
        visible: ori.weather.temp !== undefined
        Icon { name: ori.weather.icon || "cloud"; width: 34; height: 34; color: Theme.muted; anchors.verticalCenter: parent.verticalCenter }
        Text {
            text: (ori.weather.temp !== undefined ? ori.weather.temp : "") + "°"
            font.family: Theme.uiFont; font.pixelSize: 28; font.weight: Font.Bold
            color: Theme.muted
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // The digits.
    Row {
        id: digits
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 6
        spacing: -112 - ori.clockWeight

        Digit { value: page.hh[0]; tint: Theme.digits[0]; z: 1 }
        Digit { value: page.hh[1]; tint: Theme.digits[1]; z: 2 }
        Item {
            width: 150; height: 10; z: 5
            anchors.verticalCenter: parent.verticalCenter
            Column {
                anchors.centerIn: parent
                spacing: 96
                Repeater {
                    model: 2
                    Rectangle {
                        width: 74; height: 74; radius: 37
                        color: Theme.dark ? "#ffffff" : "#ffffff"
                        opacity: Theme.dark ? 0.92 : 1
                        border.width: Theme.dark ? 0 : 1
                        border.color: Qt.rgba(0, 0, 0, 0.04)
                    }
                }
            }
        }
        Digit { value: page.mm[0]; tint: Theme.digits[2]; z: 3 }
        Digit { value: page.mm[1]; tint: Theme.digits[3]; z: 4 }
    }

    // Under the clock: next alarm or running timer, very quiet.
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 118
        property var next: {
            var best = null
            for (var i = 0; i < ori.alarms.length; i++) {
                var a = ori.alarms[i]
                if (a.enabled && a.next && (!best || a.next < best.next)) best = a
            }
            return best
        }
        visible: next !== null
        text: next ? "Alarm " + next.time + (next.label ? " · " + next.label : "") : ""
        font.family: Theme.uiFont; font.pixelSize: 22; font.weight: Font.DemiBold
        color: Theme.muted
    }

    // Vertical swipe changes the palette; long press flips light/dark.
    MouseArea {
        anchors.fill: parent
        z: -1
        property real startY
        onPressed: function(m) { startY = m.y }
        onReleased: function(m) { if (Math.abs(m.y - startY) > 120) page.cyclePalette(m.y < startY ? 1 : -1) }
        onPressAndHold: ori.run("ui.theme", { mode: "toggle" })
    }

    component Digit: Item {
        id: d
        property string value: "0"
        property color tint: "#1d7fe6"
        // Extra thickness in pixels on top of Nunito Black (settable in ori.toml: clock_weight).
        property real bold: ori.clockWeight
        width: 340
        height: 520

        // The glyph is stamped in a small circle of copies, then flattened into one
        // layer, which makes the strokes fatter while keeping the rounded ends.
        Item {
            id: glyph
            x: -100; y: -120
            width: d.width + 200; height: d.height + 240
            opacity: 0.94
            layer.enabled: true
            layer.smooth: true
            Repeater {
                model: d.bold > 0 ? 17 : 1
                Text {
                    required property int index
                    readonly property real a: index * Math.PI * 2 / 16
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: index === 0 ? 0 : Math.cos(a) * d.bold
                    anchors.verticalCenterOffset: -12 + (index === 0 ? 0 : Math.sin(a) * d.bold)
                    text: d.value
                    font.family: Theme.clockFont
                    font.pixelSize: 560
                    font.weight: Font.Black
                    color: d.tint
                    Behavior on color { ColorAnimation { duration: 700 } }
                }
            }
        }
        // A soft "roll" whenever the digit changes.
        onValueChanged: roll.restart()
        SequentialAnimation {
            id: roll
            ParallelAnimation {
                NumberAnimation { target: glyph; property: "y"; from: -170; to: -120; duration: 520; easing.type: Easing.OutBack; easing.overshoot: 1.4 }
                NumberAnimation { target: glyph; property: "opacity"; from: 0; to: 0.94; duration: 320; easing.type: Easing.OutCubic }
                NumberAnimation { target: glyph; property: "scale"; from: 0.92; to: 1; duration: 520; easing.type: Easing.OutBack }
            }
        }
    }
}

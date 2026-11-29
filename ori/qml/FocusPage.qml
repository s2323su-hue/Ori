import QtQuick
import QtQuick.Shapes
import "."

// Pomodoro: 25 min focus, 5 min break, a long break after every 4 focus rounds.
// Tap the ring (or press knob 2) to start / pause. Turn knob 2 to change the
// minutes while it's stopped. When a round ends Ori chimes and moves on; breaks
// start by themselves, focus rounds wait for you.
Item {
    id: page
    readonly property var lengths: ({ focus: 25, short: 5, long: 15 })
    readonly property var names: ({ focus: "Focus", short: "Short break", long: "Long break" })
    property string mode: "focus"
    property int minutes: lengths[mode]
    property bool running: false
    property real endsAt: 0                 // ms since epoch, while running
    property real leftMs: minutes * 60000   // while paused / stopped
    property int done: 0                    // focus rounds finished today
    property int inCycle: 0                 // focus rounds since the last long break (0-3)
    readonly property real totalMs: minutes * 60000
    readonly property real progress: 1 - leftMs / Math.max(1, totalMs)
    readonly property color tint: mode === "focus" ? Theme.digits[0] : Theme.digits[2]

    function fmt(ms) {
        var s = Math.max(0, Math.ceil(ms / 1000))
        return Math.floor(s / 60) + ":" + ("0" + s % 60).slice(-2)
    }
    function start() { if (!running) { endsAt = Date.now() + leftMs; running = true; publish() } }
    function pause() { if (running) { leftMs = Math.max(0, endsAt - Date.now()); running = false; publish() } }
    function toggle() { running ? pause() : start() }
    function reset() { running = false; leftMs = minutes * 60000; publish() }
    function setMode(m) { running = false; mode = m; minutes = lengths[m]; leftMs = minutes * 60000; publish() }
    function finish() {
        running = false
        ori.run("sound.chime", {})
        if (mode === "focus") {
            done++; inCycle++
            var next = inCycle >= 4 ? "long" : "short"
            if (next === "long") inCycle = 0
            setMode(next)
            ori.run("ui.toast", { text: next === "long" ? "Great work. Long break!" : "Break time" })
            start()                          // breaks start by themselves
        } else {
            setMode("focus")
            ori.run("ui.toast", { text: "Break's over. Tap to focus" })
        }
    }
    // Let the clock page show a running round.
    function publish() {
        ori.set_focus({ running: running, mode: mode, name: names[mode], endsAt: endsAt, leftMs: leftMs })
    }

    // knob 2: turn = minutes (when stopped), press = start / pause
    function knob(kind, dir) {
        if (kind === "press") toggle()
        else if (kind === "turn" && !running) {
            minutes = Math.max(1, Math.min(90, minutes + dir))
            leftMs = minutes * 60000
            publish()
        }
    }

    Timer {
        interval: 200; repeat: true; running: page.running
        onTriggered: {
            page.leftMs = Math.max(0, page.endsAt - Date.now())
            if (page.leftMs <= 0) page.finish()
        }
    }
    Connections {
        target: ori
        function onFocusCommand(action) {
            if (action === "start") page.start()
            else if (action === "pause") page.pause()
            else if (action === "stop") page.reset()
            else if (action === "break") { page.setMode("short"); page.start() }
        }
    }

    Text {
        x: 64; y: 44
        text: "Focus"
        font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink
    }

    // ---------------- the ring ----------------
    Item {
        id: ring
        width: 470; height: 470
        x: 120; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 10
        scale: ringTap.pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: 160 } }

        Shape {
            anchors.fill: parent
            layer.enabled: true; layer.samples: 8
            ShapePath {
                strokeColor: Theme.track; strokeWidth: 26; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: 235; centerY: 235; radiusX: 210; radiusY: 210; startAngle: -90; sweepAngle: 360 }
            }
            ShapePath {
                strokeColor: page.tint; strokeWidth: 26; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: 235; centerY: 235; radiusX: 210; radiusY: 210; startAngle: -90
                               sweepAngle: Math.max(0.01, 360 * (1 - page.progress)) }
            }
        }
        // breathing glow while running
        Rectangle {
            anchors.centerIn: parent
            width: 330; height: 330; radius: 165
            color: page.tint
            opacity: 0.08
            SequentialAnimation on scale {
                running: page.running && page.visible; loops: Animation.Infinite
                NumberAnimation { to: 1.08; duration: 2200; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.94; duration: 2200; easing.type: Easing.InOutSine }
            }
        }
        Column {
            anchors.centerIn: parent
            spacing: 2
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.fmt(page.leftMs)
                font.family: Theme.clockFont; font.pixelSize: 118; font.weight: Font.Bold
                color: Theme.ink
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.names[page.mode] + (page.running ? "" : " · paused")
                font.family: Theme.serifFont; font.italic: true; font.pixelSize: 30
                color: page.tint
            }
        }
        MouseArea { id: ringTap; anchors.fill: parent; onClicked: page.toggle() }
    }

    // ---------------- controls ----------------
    Column {
        x: 700; anchors.verticalCenter: ring.verticalCenter
        spacing: 22
        Row {
            spacing: 12
            Repeater {
                model: [["focus", "Focus"], ["short", "Break"], ["long", "Long break"]]
                Pill {
                    required property var modelData
                    text: modelData[1]; height: 58; fontSize: 19
                    on: page.mode === modelData[0]
                    onClicked: page.setMode(modelData[0])
                }
            }
        }
        Row {
            spacing: 14
            Pill { text: page.running ? "Pause" : "Start"; icon: page.running ? "pause" : "play"
                   width: 220; height: 84; fontSize: 26; iconSize: 28; on: true; onClicked: page.toggle() }
            Pill { text: "Reset"; height: 84; fontSize: 22; onClicked: page.reset() }
        }
        // rounds in this cycle
        Row {
            spacing: 14
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: 22; height: 22; radius: 11
                    color: index < page.inCycle ? page.tint : Theme.track
                    Behavior on color { ColorAnimation { duration: 300 } }
                }
            }
            Text {
                text: page.done === 1 ? "1 round today" : page.done + " rounds today"
                font.family: Theme.uiFont; font.pixelSize: 20; color: Theme.muted
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 10
            }
        }
        Text {
            text: page.running ? "" : "Turn knob 2 to change the minutes"
            font.family: Theme.uiFont; font.pixelSize: 17; color: Theme.muted
        }
    }
}

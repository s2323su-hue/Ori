import QtQuick
import "."

// Pomodoro, as a growing tree: a seed sprouts when focus starts and grows into a
// full tree in flower by the end of the round; each finished round adds a little
// tree to today's forest. 25 min focus, 5 min break, a long break after every 4.
// Tap the tree (or press knob 2) to start / pause. Turn knob 2 to change the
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
    // focus rounds finished today (kept by Ori, so a restart doesn't lose them)
    readonly property var todayTrees: (ori.garden && ori.garden.date === Qt.formatDate(new Date(), "yyyy-MM-dd")) ? (ori.garden.trees || []) : []
    readonly property int done: todayTrees.length
    property bool showGarden: false
    Component.onCompleted: ori.today_garden()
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
    function setMode(m) {
        running = false; mode = m; minutes = lengths[m]; leftMs = minutes * 60000
        if (m === "focus") treeSeed = Math.floor(Math.random() * 100000) + 1   // a new tree each round
        publish()
    }
    function finish() {
        running = false
        ori.run("sound.chime", {})
        if (mode === "focus") {
            ori.plant_tree(treeSeed, minutes)        // this round's tree goes into today's garden
            inCycle++
            var next = inCycle >= 4 ? "long" : "short"
            if (next === "long") inCycle = 0
            setMode(next)
            ori.run("ui.toast", { text: next === "long" ? "Great work. Look at your garden!" : "Break time" })
            if (next === "long") showGarden = true    // a full set done: show the garden
            start()                          // breaks start by themselves
        } else {
            setMode("focus")
            ori.run("ui.toast", { text: "Break's over. Tap to focus" })
        }
    }
    // Let the clock page show a running round.
    // Also shared with the Art Matrix (seed = this round's tree, so it grows the same one).
    function publish() {
        ori.set_focus({ running: running, mode: mode, name: names[mode], endsAt: endsAt, leftMs: leftMs,
                        totalMs: totalMs, seed: treeSeed })
    }
    Component.onCompleted: publish()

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
            else if (action === "toggle") page.toggle()
            else if (action === "stop") page.reset()
            else if (action === "break") { page.setMode("short"); page.start() }
            else if (action === "garden") page.showGarden = true
        }
    }

    Text {
        x: 64; y: 44
        text: "Focus"
        font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink
    }

    // ---------------- the tree ----------------
    property int treeSeed: 1
    Item {
        id: stageBox
        x: 60; y: 110; width: 560; height: 600
        scale: treeTap.pressed ? 0.98 : 1
        Behavior on scale { NumberAnimation { duration: 160 } }
        TreeView {
            anchors.fill: parent
            seed: page.treeSeed
            // focus: grows with the round; break: the finished tree rests
            progress: page.mode === "focus" ? page.progress : 1
            swaying: page.running
        }
        MouseArea { id: treeTap; anchors.fill: parent; onClicked: page.toggle() }
    }

    // ---------------- controls ----------------
    Column {
        x: 690; anchors.verticalCenter: stageBox.verticalCenter
        spacing: 22
        Column {
            spacing: 0
            Text {
                text: page.fmt(page.leftMs)
                font.family: Theme.clockFont; font.pixelSize: 112; font.weight: Font.Bold
                color: Theme.ink
            }
            Text {
                text: page.names[page.mode] + (page.running ? "" : page.leftMs < page.totalMs ? " · paused" : "")
                font.family: Theme.serifFont; font.italic: true; font.pixelSize: 30
                color: page.tint
            }
        }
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
        // today's forest: one little tree per finished focus round
        Column {
            spacing: 6
            Text {
                text: page.done === 0 ? "Grow your first tree today" : page.done === 1 ? "Today's forest · 1 tree" : "Today's forest · " + page.done + " trees"
                font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.muted
            }
            Row {
                spacing: -6
                Repeater {
                    model: Math.min(page.done, 10)
                    TreeView {
                        required property int index
                        width: 52; height: 62
                        seed: page.todayTrees[index] || index + 1
                        progress: 1
                        showGround: false
                    }
                }
                Text {
                    visible: page.done > 10
                    text: "+" + (page.done - 10)
                    font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
        Pill { text: "Garden"; height: 54; fontSize: 18; visible: page.done > 0; onClicked: page.showGarden = true }
        Text {
            text: page.running ? "" : "Turn knob 2 to change the minutes"
            font.family: Theme.uiFont; font.pixelSize: 17; color: Theme.muted
        }
    }

    // ---------------- today's garden ----------------
    GardenView {
        anchors.fill: parent
        z: 50
        visible: opacity > 0
        opacity: page.showGarden ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 500 } }
        trees: page.showGarden ? page.todayTrees : []      // re-plant (and pop in) each time it opens
        minutes: ori.garden.minutes || 0
        onCloseRequested: page.showGarden = false
    }
}

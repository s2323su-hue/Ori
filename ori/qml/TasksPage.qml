import QtQuick
import "."

// Notion tasks. Today / Upcoming / All; tap the circle to tick a task off
// (it's sent to Notion), "Add" types a new one. Knob 2: turn = scroll,
// press = next view.
Item {
    id: page
    property string view: "today"            // today | upcoming | all
    property var ticking: ({})                // ids just ticked: stay visible a moment
    property date now: new Date()
    Timer { interval: 60000; running: true; repeat: true; onTriggered: page.now = new Date() }

    function pad(n) { return (n < 10 ? "0" : "") + n }
    function iso(d) { return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) }
    readonly property string today: iso(now)
    readonly property string tomorrow: iso(new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1))

    function knob(kind, dir) {
        if (kind === "turn") list.flick(0, -dir * 900)
        else if (kind === "press") view = view === "today" ? "upcoming" : view === "upcoming" ? "all" : "today"
    }

    function inView(t, v) {
        if (t.done && !ticking[t.id]) return false
        if (v === "today") return !!t.due && t.due <= today
        if (v === "upcoming") return !!t.due && t.due > today
        return true
    }
    function countFor(v) {
        var n = 0, list = ori.tasks
        for (var i = 0; i < list.length; i++) if (!list[i].done && inView(list[i], v)) n++
        return n
    }
    readonly property var shown: {
        var out = [], list = ori.tasks
        for (var i = 0; i < list.length; i++) if (inView(list[i], view)) out.push(list[i])
        out.sort(function (a, b) {
            var ad = a.due || "9999", bd = b.due || "9999"
            return ad < bd ? -1 : ad > bd ? 1 : a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1
        })
        return out
    }
    function dueText(d) {
        if (!d) return ""
        if (d === today) return "Today"
        if (d === tomorrow) return "Tomorrow"
        var p = d.split("-"), dt = new Date(+p[0], +p[1] - 1, +p[2])
        var label = Qt.formatDate(dt, d.substr(0, 4) === today.substr(0, 4) ? "ddd d MMM" : "d MMM yyyy")
        return d < today ? "Overdue · " + label : label
    }
    function tick(t) {
        var m = Object.assign({}, ticking); m[t.id] = true; ticking = m
        ori.run("tasks.done", { id: t.id, done: true })
        untick.ids.push(t.id); untick.restart()
    }
    Timer {   // after the tick animation, let finished tasks leave the list
        id: untick
        property var ids: []
        interval: 1400
        onTriggered: { var m = Object.assign({}, page.ticking); for (var i = 0; i < ids.length; i++) delete m[ids[i]]; ids = []; page.ticking = m }
    }

    // ---------------- header ----------------
    Item {
        id: header
        x: 64; y: 40; width: parent.width - 128; height: 140
        Text {
            id: title
            text: "Tasks"
            font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink
        }
        Text {
            anchors.left: title.right; anchors.leftMargin: 18; anchors.baseline: title.baseline
            text: ori.tasksStatus === "not_connected" ? "Notion isn't connected"
                : ori.tasksStatus === "offline" ? "Offline · showing saved tasks"
                : ori.tasksStatus === "error" ? "Couldn't reach Notion · retrying"
                : ori.tasksStatus === "loading" ? "Syncing with Notion…"
                : "from Notion"
            font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted
        }
        Pill {
            anchors.right: parent.right; y: 4
            icon: "plus"; text: "Add"; height: 60; fontSize: 20; iconSize: 22
            onClicked: { draft.text = ""; kb.shown = true }
        }
        // Today · Upcoming · All
        Row {
            y: 82; spacing: 10
            Repeater {
                model: [{ k: "today", label: "Today" }, { k: "upcoming", label: "Upcoming" }, { k: "all", label: "All" }]
                delegate: Pill {
                    required property var modelData
                    height: 50; fontSize: 18
                    on: page.view === modelData.k
                    text: modelData.label + "  " + page.countFor(modelData.k)
                    onClicked: page.view = modelData.k
                }
            }
        }
    }

    // ---------------- list ----------------
    ListView {
        id: list
        x: 64; width: parent.width - 128
        anchors.top: header.bottom; anchors.topMargin: 14
        anchors.bottom: parent.bottom; anchors.bottomMargin: 112
        clip: true; spacing: 12
        model: page.shown
        add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 260 } }
        displaced: Transition { NumberAnimation { properties: "y"; duration: 300; easing.type: Easing.OutCubic } }
        delegate: Item {
            id: row
            required property var modelData
            readonly property bool done: !!page.ticking[modelData.id] || modelData.done
            width: list.width
            height: Math.max(92, nameText.implicitHeight + (meta.visible ? 58 : 40))
            opacity: done ? 0.55 : 1
            Behavior on opacity { NumberAnimation { duration: 300 } }

            Glass { anchors.fill: parent; radius: 24 }

            // the circle
            Item {
                id: circle
                x: 18; anchors.verticalCenter: parent.verticalCenter
                width: 48; height: 48
                Rectangle {
                    anchors.centerIn: parent
                    width: 38; height: 38; radius: 19
                    color: row.done ? Theme.accent : "transparent"
                    border.width: row.done ? 0 : 2.5
                    border.color: Theme.muted
                    scale: row.done ? 1 : 0.96
                    Behavior on color { ColorAnimation { duration: 200 } }
                    Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                    Canvas {
                        anchors.fill: parent
                        visible: row.done
                        onVisibleChanged: requestPaint()
                        onPaint: {
                            var g = getContext("2d"); g.reset()
                            g.strokeStyle = "#ffffff"; g.lineWidth = 3.5; g.lineCap = "round"; g.lineJoin = "round"
                            g.beginPath(); g.moveTo(width * 0.28, height * 0.52); g.lineTo(width * 0.44, height * 0.68)
                            g.lineTo(width * 0.73, height * 0.35); g.stroke()
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent; anchors.margins: -14
                    onClicked: if (!row.done) page.tick(row.modelData)
                }
            }

            Column {
                x: 84; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - 24; spacing: 8
                Text {
                    id: nameText
                    width: parent.width
                    text: row.modelData.name
                    wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                    font.family: Theme.uiFont; font.pixelSize: 24; font.weight: Font.DemiBold
                    font.strikeout: row.done
                    color: Theme.ink
                }
                Row {
                    id: meta
                    spacing: 8
                    visible: !!row.modelData.due || !!row.modelData.category || !!row.modelData.priority
                    Text {
                        visible: !!row.modelData.due
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.dueText(row.modelData.due)
                        font.family: Theme.uiFont; font.pixelSize: 16; font.weight: Font.Medium
                        color: row.modelData.due && row.modelData.due < page.today ? "#e5484d" : Theme.muted
                        rightPadding: 4
                    }
                    Chip { label: row.modelData.category; tint: row.modelData.category_color }
                    Chip { label: row.modelData.priority; tint: row.modelData.priority_color }
                }
            }
        }
    }

    Column {
        anchors.horizontalCenter: list.horizontalCenter
        anchors.top: list.top; anchors.topMargin: 90
        spacing: 10
        visible: page.shown.length === 0
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: ori.tasksStatus === "not_connected" ? "Connect Notion to see your tasks"
                : page.view === "today" ? "Nothing due today" : page.view === "upcoming" ? "Nothing coming up" : "All done"
            font.family: Theme.serifFont; font.italic: true; font.pixelSize: 44; color: Theme.ink
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: ori.tasksStatus === "not_connected"
                ? "Ori uses the Notion settings from your old app (see the README)."
                : "Say \"Hey Ori, add … to my list\" or tap Add."
            font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted
        }
    }

    // ---------------- new task ----------------
    Rectangle {
        id: field
        visible: kb.shown
        z: 21
        x: 64; width: parent.width - 128; height: 72; radius: 36
        y: kb.y - height - 16
        color: Theme.dark ? "#26262b" : "#ffffff"
        border.color: Theme.accent; border.width: 2
        Text {
            x: 30; anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 200; elide: Text.ElideLeft
            text: draft.text || "New task"
            font.family: Theme.uiFont; font.pixelSize: 26
            font.weight: draft.text ? Font.DemiBold : Font.Normal
            color: draft.text ? Theme.ink : Theme.muted
        }
        Item { id: draft; property string text: "" }
        Pill {
            anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
            text: "Add"; height: 54; fontSize: 20; on: true
            onClicked: page.submit()
        }
    }
    function submit() {
        kb.shown = false
        var name = draft.text.trim()
        if (name) {
            var due = page.view === "today" ? page.today : ""
            ori.run("tasks.add", { name: name, due: due })
        }
        draft.text = ""
    }
    Rectangle {   // tap outside to cancel
        anchors.fill: parent; z: 19
        visible: kb.shown
        color: Qt.rgba(0, 0, 0, Theme.dark ? 0.45 : 0.18)
        MouseArea { anchors.fill: parent; onClicked: kb.shown = false }
    }
    OriKeyboard {
        id: kb
        z: 20
        width: parent.width
        target: draft
        y: shown ? parent.height - height : parent.height
        Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        onHideRequested: shown = false
        onAccepted: page.submit()
    }

    // Notion-coloured tag.
    component Chip: Rectangle {
        property string label: ""
        property color tint: "#8a9aa3"
        visible: label !== ""
        height: 30; radius: 15
        width: chipText.implicitWidth + 26
        color: Qt.rgba(tint.r, tint.g, tint.b, Theme.dark ? 0.28 : 0.16)
        Text {
            id: chipText
            anchors.centerIn: parent
            text: parent.label
            font.family: Theme.uiFont; font.pixelSize: 15; font.weight: Font.DemiBold
            color: Theme.dark ? Qt.lighter(parent.tint, 1.35) : Qt.darker(parent.tint, 1.25)
        }
    }
}

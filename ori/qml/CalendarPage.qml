import QtQuick
import "."

// Full month view. Tap a day to see its events; swipe up/down (or knob 2) to change month.
Item {
    id: page
    property date now: new Date()
    property int viewYear: now.getFullYear()
    property int viewMonth: now.getMonth() + 1          // 1..12
    property string selected: iso(now)
    property int slideDir: 0

    Timer { interval: 60000; running: true; repeat: true; onTriggered: page.now = new Date() }

    // ---------- helpers ----------
    function pad(n) { return (n < 10 ? "0" : "") + n }
    function iso(d) { return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) }
    function fromIso(s) { var p = s.split("-"); return new Date(+p[0], +p[1] - 1, +p[2]) }
    readonly property string todayIso: iso(now)

    // Google's event colours; events without one use the clock palette accent.
    readonly property var googleColors: ({
        "1": "#7986cb", "2": "#33b679", "3": "#8e24aa", "4": "#e67c73", "5": "#f6bf26", "6": "#f4511e",
        "7": "#039be5", "8": "#616161", "9": "#3f51b5", "10": "#0b8043", "11": "#d50000"
    })
    function eventColor(e) {
        if (e.color && e.color.charAt(0) === "#") return e.color   // the calendar's own colour
        return googleColors[e.color] || Theme.accent
    }

    // date string -> [events], with multi-day events on every day they cover.
    readonly property var dayMap: {
        var map = {}
        var list = ori.events
        for (var i = 0; i < list.length; i++) {
            var e = list[i]
            var d = fromIso(e.date), last = fromIso(e.end || e.date)
            for (var guard = 0; d <= last && guard < 62; guard++) {
                var k = iso(d)
                if (!map[k]) map[k] = []
                map[k].push(e)
                d = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1)
            }
        }
        return map
    }

    // 42 cells starting on the Monday on/before the 1st.
    readonly property var cells: {
        var first = new Date(viewYear, viewMonth - 1, 1)
        var offset = (first.getDay() + 6) % 7
        var out = []
        for (var i = 0; i < 42; i++) {
            var d = new Date(viewYear, viewMonth - 1, 1 - offset + i)
            out.push({ iso: iso(d), day: d.getDate(), inMonth: d.getMonth() === viewMonth - 1 })
        }
        return out
    }

    function goMonth(delta) {
        var d = new Date(viewYear, viewMonth - 1 + delta, 1)
        slideDir = delta > 0 ? 1 : -1
        viewYear = d.getFullYear()
        viewMonth = d.getMonth() + 1
        slide.restart()
    }
    function goToday() {
        var t = new Date()
        if (t.getFullYear() !== viewYear || t.getMonth() + 1 !== viewMonth) {
            slideDir = (t.getFullYear() * 12 + t.getMonth()) > (viewYear * 12 + viewMonth - 1) ? 1 : -1
            viewYear = t.getFullYear(); viewMonth = t.getMonth() + 1
            slide.restart()
        }
        selected = iso(t)
    }
    onViewYearChanged: ori.run("calendar.month", { year: viewYear, month: viewMonth })
    onViewMonthChanged: ori.run("calendar.month", { year: viewYear, month: viewMonth })

    // knob 2: turn = month, press = back to today
    function knob(kind, dir) {
        if (kind === "turn") goMonth(dir)
        else if (kind === "press") goToday()
    }

    // ---------- header ----------
    Row {
        x: 56; y: 34
        spacing: 16
        Text {
            id: monthName
            text: Qt.formatDate(new Date(page.viewYear, page.viewMonth - 1, 1), "MMMM")
            font.family: Theme.uiFont; font.pixelSize: 56; font.weight: Font.Black; color: Theme.ink
        }
        Text {
            anchors.baseline: monthName.baseline
            text: page.viewYear
            font.family: Theme.serifFont; font.italic: true; font.pixelSize: 44; color: Theme.accent
        }
    }
    Row {
        x: 56 + 720 - width; y: 40
        spacing: 10
        Pill { text: "Today"; height: 56; fontSize: 19; visible: page.selected !== page.todayIso || page.viewMonth !== page.now.getMonth() + 1; onClicked: page.goToday() }
        Pill { icon: "prev"; width: 56; height: 56; iconSize: 20; onClicked: page.goMonth(-1) }
        Pill { icon: "next"; width: 56; height: 56; iconSize: 20; onClicked: page.goMonth(1) }
    }

    // ---------- weekday names ----------
    Row {
        x: 56; y: 128
        Repeater {
            model: ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
            Text {
                required property string modelData
                required property int index
                width: 720 / 7
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                font.family: Theme.uiFont; font.pixelSize: 16; font.weight: Font.Bold; font.letterSpacing: 1.5
                color: index >= 5 ? Theme.accent : Theme.muted
            }
        }
    }

    // ---------- the month grid ----------
    Item {
        id: gridBox
        x: 56; y: 162; width: 720; height: 6 * 86
        clip: true

        Grid {
            id: grid
            columns: 7
            Repeater {
                model: page.cells
                delegate: Item {
                    id: cell
                    required property var modelData
                    readonly property bool isToday: modelData.iso === page.todayIso
                    readonly property bool isSel: modelData.iso === page.selected
                    readonly property var evs: page.dayMap[modelData.iso] || []
                    width: 720 / 7; height: 86
                    opacity: modelData.inMonth ? 1 : 0.32

                    Rectangle {
                        id: dot
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 8; width: 54; height: 54; radius: 27
                        color: cell.isToday ? Theme.accent : (cell.isSel ? Theme.glassHi : "transparent")
                        border.width: cell.isSel && !cell.isToday ? 2 : 0
                        border.color: Theme.ink
                        scale: cell.isSel ? 1.0 : 0.94
                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
                        Behavior on color { ColorAnimation { duration: 180 } }
                    }
                    Text {
                        anchors.centerIn: dot
                        text: modelData.day
                        font.family: Theme.uiFont; font.pixelSize: 26
                        font.weight: cell.isToday || cell.isSel ? Font.Black : Font.DemiBold
                        color: cell.isToday ? "#ffffff" : Theme.ink
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 68
                        spacing: 5
                        Repeater {
                            model: Math.min(3, cell.evs.length)
                            Rectangle {
                                required property int index
                                width: 8; height: 8; radius: 4
                                color: page.eventColor(cell.evs[index])
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (!modelData.inMonth) page.goMonth(modelData.iso < page.cells[10].iso ? -1 : 1)
                            page.selected = modelData.iso
                        }
                    }
                }
            }
        }

        // Swipe up/down on the grid to change month.
        MouseArea {
            anchors.fill: parent
            z: -1
            property real startY
            onPressed: function(m) { startY = m.y }
            onReleased: function(m) { if (Math.abs(m.y - startY) > 80) page.goMonth(m.y < startY ? 1 : -1) }
        }

        ParallelAnimation {
            id: slide
            NumberAnimation { target: grid; property: "y"; from: page.slideDir * 70; to: 0; duration: 380; easing.type: Easing.OutCubic }
            NumberAnimation { target: grid; property: "opacity"; from: 0; to: 1; duration: 300; easing.type: Easing.OutCubic }
        }
    }

    // ---------- selected day ----------
    Glass {
        id: panel
        x: 820; y: 34; width: parent.width - x - 56; height: 650
        readonly property var dayEvents: page.dayMap[page.selected] || []

        Text {
            x: 30; y: 26
            text: Qt.formatDate(page.fromIso(page.selected), "dddd")
            font.family: Theme.uiFont; font.pixelSize: 38; font.weight: Font.Black; color: Theme.ink
        }
        Text {
            x: 32; y: 76
            text: page.selected === page.todayIso ? "Today · " + Qt.formatDate(page.fromIso(page.selected), "d MMMM")
                                                  : Qt.formatDate(page.fromIso(page.selected), "d MMMM")
            font.family: Theme.serifFont; font.italic: true; font.pixelSize: 28; color: Theme.accent
        }

        ListView {
            id: dayList
            x: 20; y: 132; width: parent.width - 40; height: parent.height - y - 20
            clip: true; spacing: 10
            model: panel.dayEvents
            add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200 } }
            delegate: Item {
                required property var modelData
                width: dayList.width; height: 84
                Rectangle {
                    anchors.fill: parent; radius: 20
                    color: Theme.dark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(0, 0, 0, 0.035)
                }
                Rectangle { x: 14; y: 16; width: 6; height: parent.height - 32; radius: 3; color: page.eventColor(modelData) }
                Text {
                    x: 34; y: 14; width: parent.width - 50
                    text: modelData.title; elide: Text.ElideRight
                    font.family: Theme.uiFont; font.pixelSize: 22; font.weight: Font.Bold; color: Theme.ink
                }
                Text {
                    x: 34; y: 48; width: parent.width - 50; elide: Text.ElideRight
                    text: (modelData.time ? modelData.time + (modelData.until ? " – " + modelData.until : "") : "All day")
                          + (modelData.location ? "  ·  " + modelData.location : "")
                    font.family: Theme.uiFont; font.pixelSize: 17; color: Theme.muted
                }
            }
        }
        Text {
            anchors.centerIn: dayList
            visible: panel.dayEvents.length === 0
            text: ori.calendarStatus === "needs_signin" ? "Calendar needs signing in\n(run ori-google-signin)" : "Nothing planned"
            horizontalAlignment: Text.AlignHCenter
            font.family: Theme.serifFont; font.italic: true; font.pixelSize: 30; color: Theme.muted
        }
    }
}

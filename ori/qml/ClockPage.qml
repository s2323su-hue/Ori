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

    // The digits. Size, thickness and font come from ori.toml ([display] clock_size,
    // clock_weight, clock_font) so they can be tuned without touching code.
    readonly property real sz: ori.clockSize
    Row {
        id: digits
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -48
        spacing: -page.sz * 0.12 - ori.clockWeight

        Digit { value: page.hh[0]; tint: Theme.digits[0]; z: 1; phase: 0 }
        Digit { value: page.hh[1]; tint: Theme.digits[1]; z: 2; phase: 900 }
        Item {
            width: page.sz * 0.34; height: 10; z: 5
            anchors.verticalCenter: parent.verticalCenter
            Column {
                anchors.centerIn: parent
                spacing: page.sz * 0.18
                Repeater {
                    model: 2
                    // The two dots take the colours of the digits either side of them,
                    // float out of step like the digits, and hop on every second.
                    Rectangle {
                        id: dot
                        required property int index
                        width: page.sz * 0.15; height: width; radius: width / 2
                        color: Theme.digits[index === 0 ? 1 : 2]
                        opacity: 0.95
                        Behavior on color { ColorAnimation { duration: 700 } }
                        transform: [ Translate { id: dotFloat }, Translate { id: dotHop } ]
                        SequentialAnimation {
                            running: page.visible; loops: Animation.Infinite
                            PauseAnimation { duration: dot.index * 1300 }
                            SequentialAnimation {
                                loops: Animation.Infinite
                                NumberAnimation { target: dotFloat; property: "y"; to: -page.sz * 0.025; duration: 2100; easing.type: Easing.InOutSine }
                                NumberAnimation { target: dotFloat; property: "y"; to: page.sz * 0.025; duration: 2100; easing.type: Easing.InOutSine }
                            }
                        }
                        // a little squishy hop each second
                        Connections {
                            target: page
                            function onNowChanged() { if (page.visible) hop.restart() }
                        }
                        SequentialAnimation {
                            id: hop
                            PauseAnimation { duration: dot.index * 120 }
                            ParallelAnimation {      // up, a little stretched
                                NumberAnimation { target: dotHop; property: "y"; to: -page.sz * 0.05; duration: 160; easing.type: Easing.OutQuad }
                                NumberAnimation { target: dot; property: "scale"; to: 1.12; duration: 160; easing.type: Easing.OutQuad }
                            }
                            ParallelAnimation {      // and down with a bounce
                                NumberAnimation { target: dotHop; property: "y"; to: 0; duration: 520; easing.type: Easing.OutBounce }
                                NumberAnimation { target: dot; property: "scale"; to: 1.0; duration: 520; easing.type: Easing.OutElastic; easing.amplitude: 1.1; easing.period: 0.4 }
                            }
                        }
                    }
                }
            }
        }
        Digit { value: page.mm[0]; tint: Theme.digits[2]; z: 3; phase: 1700 }
        Digit { value: page.mm[1]; tint: Theme.digits[3]; z: 4; phase: 2500 }
    }

    // ---------------- widgets under the clock ----------------
    // Today (a little calendar tile + what's next), the next alarm, and a running
    // Focus round. Tap one to open its page.
    readonly property string todayIso: Qt.formatDate(now, "yyyy-MM-dd")
    readonly property var todays: {
        var out = [], hm = Qt.formatTime(now, "HH:mm")
        for (var i = 0; i < ori.events.length; i++) {
            var e = ori.events[i]
            if (e.date <= todayIso && todayIso <= (e.end || e.date)) out.push(e)
        }
        out.sort(function(x, y) { return (x.time || "00:00") < (y.time || "00:00") ? -1 : 1 })
        return out
    }
    readonly property var nextEvent: {
        var hm = Qt.formatTime(now, "HH:mm")
        for (var i = 0; i < todays.length; i++)
            if (!todays[i].time || (todays[i].until || todays[i].time) >= hm) return todays[i]
        return null
    }
    readonly property var nextAlarm: {
        var best = null
        for (var i = 0; i < ori.alarms.length; i++) {
            var a = ori.alarms[i]
            if (a.enabled && a.next && (!best || a.next < best.next)) best = a
        }
        return best
    }
    readonly property bool focusOn: ori.focus.running === true

    Row {
        id: widgets
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 104
        spacing: 16
        opacity: 0.96

        // Today
        Widget {
            width: Math.max(340, todayText.implicitWidth + 130)
            onTapped: ori.go("calendar")
            // mini calendar tile
            Rectangle {
                x: 12; anchors.verticalCenter: parent.verticalCenter
                width: 58; height: 58; radius: 14
                color: Theme.dark ? "#1f1f24" : "#ffffff"
                border.width: Theme.dark ? 0 : 1; border.color: Qt.rgba(0, 0, 0, 0.06)
                Column {
                    anchors.centerIn: parent
                    spacing: -4
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatDate(page.now, "ddd").toUpperCase()
                           font.family: Theme.uiFont; font.pixelSize: 12; font.weight: Font.Black; color: Theme.digits[0] }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatDate(page.now, "d")
                           font.family: Theme.clockFont; font.pixelSize: 32; font.weight: Font.Bold; color: Theme.ink }
                }
            }
            Column {
                id: todayText
                x: 86; anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    text: page.nextEvent ? (page.nextEvent.time ? page.nextEvent.time + "  " : "") + page.nextEvent.title
                          : ori.calendarStatus === "needs_signin" ? "Calendar needs sign-in" : "Nothing else today"
                    width: Math.min(implicitWidth, 300); elide: Text.ElideRight
                    font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.ink
                }
                Text {
                    readonly property int more: page.nextEvent ? page.todays.length - page.todays.indexOf(page.nextEvent) - 1 : 0
                    text: page.nextEvent ? (more > 0 ? "+" + more + " more today" : "Last thing today")
                          : page.todays.length ? page.todays.length + " done today" : "Free day"
                    font.family: Theme.uiFont; font.pixelSize: 15; color: Theme.muted
                }
            }
        }

        // Next alarm
        Widget {
            visible: page.nextAlarm !== null
            width: alarmRow.implicitWidth + 40
            onTapped: ori.go("alarms")
            Row {
                id: alarmRow
                anchors.centerIn: parent
                spacing: 10
                Icon { name: "alarm"; width: 26; height: 26; color: Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text { text: page.nextAlarm ? page.nextAlarm.time : ""
                           font.family: Theme.clockFont; font.pixelSize: 26; font.weight: Font.Bold; color: Theme.ink }
                    Text { text: page.nextAlarm ? (page.nextAlarm.label || page.nextAlarm.repeat) : ""
                           font.family: Theme.uiFont; font.pixelSize: 14; color: Theme.muted }
                }
            }
        }

        // Focus round in progress
        Widget {
            visible: page.focusOn
            width: focusRow.implicitWidth + 40
            onTapped: ori.go("focus")
            Row {
                id: focusRow
                anchors.centerIn: parent
                spacing: 10
                Rectangle { width: 14; height: 14; radius: 7; color: Theme.digits[0]; anchors.verticalCenter: parent.verticalCenter
                    SequentialAnimation on opacity { running: page.focusOn && page.visible; loops: Animation.Infinite
                        NumberAnimation { to: 0.3; duration: 800 } NumberAnimation { to: 1; duration: 800 } } }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        text: {
                            var ms = Math.max(0, (ori.focus.endsAt || 0) - page.now.getTime())
                            var sec = Math.ceil(ms / 1000)
                            return Math.floor(sec / 60) + ":" + ("0" + sec % 60).slice(-2)
                        }
                        font.family: Theme.clockFont; font.pixelSize: 26; font.weight: Font.Bold; color: Theme.ink
                    }
                    Text { text: ori.focus.name || "Focus"; font.family: Theme.uiFont; font.pixelSize: 14; color: Theme.muted }
                }
            }
        }
    }

    component Widget: Item {
        id: w
        signal tapped()
        default property alias content: inner.data
        height: 82
        scale: wma.pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 140 } }
        Glass { anchors.fill: parent; radius: 26 }
        Item { id: inner; anchors.fill: parent }
        MouseArea { id: wma; anchors.fill: parent; onClicked: w.tapped() }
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
        property int phase: 0                    // so the digits bob out of step
        readonly property real sz: ori.clockSize
        property real bold: ori.clockWeight      // extra thickness in px
        width: sz * 0.64 + bold
        height: sz * 0.95

        // The glyph is stamped in a small circle of copies and flattened into one
        // layer: fatter, rounder strokes ("bubbly") that keep their soft ends.
        Item {
            id: glyph
            readonly property real pad: d.sz * 0.3
            x: -pad; y: -pad
            width: d.width + pad * 2; height: d.height + pad * 2
            opacity: 0.95
            layer.enabled: true
            layer.smooth: true
            transform: Translate { id: bob }
            Repeater {
                model: d.bold > 0 ? 17 : 1
                Text {
                    required property int index
                    readonly property real a: index * Math.PI * 2 / 16
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: index === 0 ? 0 : Math.cos(a) * d.bold
                    anchors.verticalCenterOffset: index === 0 ? 0 : Math.sin(a) * d.bold
                    text: d.value
                    font.family: Theme.clockFont
                    font.pixelSize: d.sz
                    font.weight: Theme.clockFont === "Nunito" ? Font.Black : Font.Bold
                    color: d.tint
                    Behavior on color { ColorAnimation { duration: 700 } }
                }
            }
        }

        // Gentle float, like bubbles. Out of step per digit.
        SequentialAnimation {
            running: d.visible; loops: Animation.Infinite
            PauseAnimation { duration: d.phase }
            SequentialAnimation {
                loops: Animation.Infinite
                NumberAnimation { target: bob; property: "y"; to: -d.sz * 0.012; duration: 2600; easing.type: Easing.InOutSine }
                NumberAnimation { target: bob; property: "y"; to: d.sz * 0.012; duration: 2600; easing.type: Easing.InOutSine }
            }
        }

        // A squishy pop whenever the digit changes.
        onValueChanged: pop.restart()
        SequentialAnimation {
            id: pop
            ParallelAnimation {
                NumberAnimation { target: glyph; property: "opacity"; from: 0; to: 0.95; duration: 260; easing.type: Easing.OutCubic }
                NumberAnimation { target: glyph; property: "scale"; from: 0.6; to: 1; duration: 650; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
                NumberAnimation { target: glyph; property: "y"; from: -glyph.pad - d.sz * 0.08; to: -glyph.pad; duration: 650; easing.type: Easing.OutBack; easing.overshoot: 1.6 }
            }
        }
    }
}

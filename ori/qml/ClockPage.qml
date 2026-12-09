import QtQuick
import "."

// StandBy-style clock: huge rounded digits that overlap, one colour each.
Item {
    id: page
    property date now: new Date()
    // How the clock looks (the clock face editor / "Jarvis, analogue clock"), remembered.
    readonly property var cf: ori.clockFace || ({})
    readonly property string faceName: cf.face || "bubble"
    readonly property bool h24: cf.h24 !== false
    readonly property bool mono: cf.colour === "mono"
    readonly property bool motion: cf.motion !== false
    readonly property bool widgetsOn: cf.widgets !== false && !customising
    property bool customising: sheetLoader.item ? sheetLoader.item.open : false
    // 12-hour: "7:05" (the first digit is hidden), 24-hour: "07:05".
    readonly property string hh: h24 ? Qt.formatTime(now, "hh")
                                     : ((now.getHours() % 12 || 12) < 10 ? " " : "") + (now.getHours() % 12 || 12)
    readonly property string mm: Qt.formatTime(now, "mm")
    // Fredoka and Nunito get the fat, overlapping "bubbly" digits; the other fonts stand apart.
    readonly property bool bubblyFont: Theme.clockFont === "Fredoka" || Theme.clockFont === "Nunito"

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
        visible: page.cf.date !== false && page.faceName !== "minimal" && page.faceName !== "analog" && !page.customising
        text: Qt.formatDate(page.now, "ddd d MMM").toUpperCase()
        font.family: Theme.uiFont; font.pixelSize: 26; font.weight: Font.Bold; font.letterSpacing: 2
        color: Theme.muted
    }
    Row {
        anchors.right: parent.right; anchors.rightMargin: 56; y: 36
        spacing: 10
        visible: ori.weather.temp !== undefined && page.cf.weather !== false && !page.customising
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
    readonly property real sz: ori.clockSize * (cf.size || 1)

    // While customising, the clock shrinks to the left as a live preview.
    Item {
        id: stage
        width: page.width; height: page.height
        x: page.customising ? -270 : 0
        scale: page.customising ? 0.62 : 1
        Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

    Loader {
        id: altFace
        anchors.horizontalCenter: parent.horizontalCenter
        y: page.widgetsOn ? 80 : 50
        width: parent.width; height: page.widgetsOn ? 500 : 700
        active: page.faceName !== "bubble"
        source: page.faceName === "stack" ? "FaceStack.qml" : page.faceName === "minimal" ? "FaceMinimal.qml"
              : page.faceName === "analog" ? "FaceAnalog.qml" : ""
        onStatusChanged: if (status === Loader.Error) console.warn("clock face " + page.faceName + " failed; showing bubble")
    }
    Binding { target: altFace.item; property: "now"; value: page.now; when: altFace.status === Loader.Ready }
    Binding { target: altFace.item; property: "sz"; value: page.sz; when: altFace.status === Loader.Ready }

    Row {
        id: digits
        anchors.centerIn: parent
        anchors.verticalCenterOffset: page.widgetsOn ? -48 : 0
        visible: page.faceName === "bubble" || altFace.status === Loader.Error
        spacing: page.bubblyFont ? -page.sz * 0.12 - ori.clockWeight : page.sz * 0.02

        Digit { glass: page.glassOn; value: page.hh[0]; tint: Theme.digits[0]; z: 1; phase: 0; visible: page.hh[0] !== " " }
        Digit { glass: page.glassOn; value: page.hh[1]; tint: page.mono ? Theme.digits[0] : Theme.digits[1]; z: 2; phase: 900 }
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
                        color: page.glassOn ? Qt.rgba(1, 1, 1, Theme.dark ? 0.30 : 0.55) : page.mono ? Theme.digits[0] : Theme.digits[index === 0 ? 1 : 2]
                        border.width: page.glassOn ? 1.5 : 0
                        border.color: Qt.rgba(1, 1, 1, 0.85)
                        opacity: 0.95
                        Behavior on color { ColorAnimation { duration: 700 } }
                        transform: [ Translate { id: dotFloat }, Translate { id: dotHop } ]
                        SequentialAnimation {
                            running: page.visible && page.motion; loops: Animation.Infinite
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
                            function onNowChanged() { if (page.visible && page.motion) hop.restart() }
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
        Digit { glass: page.glassOn; value: page.mm[0]; tint: page.mono ? Theme.digits[0] : Theme.digits[2]; z: 3; phase: 1700 }
        Digit { glass: page.glassOn; value: page.mm[1]; tint: page.mono ? Theme.digits[0] : Theme.digits[3]; z: 4; phase: 2500 }
        Item {
            visible: page.cf.seconds === true || !page.h24
            width: secCol.width + page.sz * 0.1; height: page.sz * 0.95; z: 6
            Column {
                id: secCol
                anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.bottomMargin: page.sz * 0.16
                spacing: 4
                Text {
                    visible: !page.h24
                    text: page.now.getHours() < 12 ? "AM" : "PM"
                    font.family: Theme.uiFont; font.pixelSize: page.sz * 0.07; font.weight: Font.Black; font.letterSpacing: 2
                    color: Theme.muted
                }
                Text {
                    visible: page.cf.seconds === true
                    text: Qt.formatTime(page.now, "ss")
                    font.family: Theme.clockFont; font.pixelSize: page.sz * 0.16; font.weight: Font.Bold
                    color: Theme.muted
                }
            }
        }
    }
    }   // stage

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
    // Glass palette: frosted-glass digits over the wallpaper (needs a wallpaper to look like glass).
    readonly property bool glassOn: ori.style === "glass" && Theme.wallOn && !Theme.red

    // Quick view: a glass tile for each part of Ori. Tap one to open its page.
    readonly property var np: ori.nowPlaying || ({})
    readonly property int lightsOn: {
        var n = 0
        for (var i = 0; i < ori.devices.length; i++)
            if ((ori.devices[i].category === "light" || ori.devices[i].category === "dd") && ori.devices[i].on) n++
        return n
    }
    readonly property int tasksDue: {
        var n = 0
        for (var i = 0; i < ori.tasks.length; i++) {
            var t = ori.tasks[i]
            if (!t.done && t.due && t.due <= todayIso) n++
        }
        return n
    }
    readonly property var busPlace: (ori.buses && ori.buses.places && ori.buses.places.length)
                                    ? ori.buses.places[ori.buses.current || 0] : null

    Row {
        id: widgets
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 104
        spacing: 14
        visible: opacity > 0.01
        opacity: !page.widgetsOn ? 0 : Theme.red ? 0.35 : 0.97
        Behavior on opacity { NumberAnimation { duration: 800 } }

        // Music player: art, song, progress, and real controls.
        Widget {
            width: 500
            onTapped: ori.go("music")
            Rectangle {
                id: artBox
                x: 14; anchors.verticalCenter: parent.verticalCenter
                width: 80; height: 80; radius: 16
                color: Theme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.06)
                Image {
                    anchors.fill: parent
                    source: page.np.artwork || ""; fillMode: Image.PreserveAspectCrop
                    asynchronous: true; visible: status === Image.Ready
                    sourceSize.width: 160; sourceSize.height: 160
                }
                Icon { anchors.centerIn: parent; width: 30; height: 30; name: "note"; color: Theme.muted
                       visible: !page.np.artwork }
            }
            Column {
                anchors.left: artBox.right; anchors.leftMargin: 14; anchors.right: controls.left; anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Text { width: parent.width; elide: Text.ElideRight
                       text: page.np.title || "Nothing playing"
                       font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.ink }
                Text { width: parent.width; elide: Text.ElideRight
                       text: page.np.artist || "Tap to choose music"
                       font.family: Theme.uiFont; font.pixelSize: 14; color: Theme.muted }
                Rectangle {
                    width: parent.width; height: 4; radius: 2; visible: !!page.np.duration_ms
                    color: Theme.dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.1)
                    Rectangle { height: 4; radius: 2; color: Theme.ink; opacity: 0.8
                                width: parent.width * Math.min(1, (page.np.progress_ms || 0) / Math.max(1, page.np.duration_ms || 1)) }
                }
            }
            Row {
                id: controls
                anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater {
                    model: [{ cmd: "music.previous", icon: "prev", big: false },
                            { cmd: "music.play_pause", icon: "", big: true },
                            { cmd: "music.next", icon: "next", big: false }]
                    delegate: Item {
                        required property var modelData
                        width: modelData.big ? 56 : 44; height: 56
                        Rectangle {
                            anchors.centerIn: parent
                            width: modelData.big ? 52 : 44; height: width; radius: width / 2
                            color: modelData.big ? Theme.ink
                                 : ctlMa.pressed ? (Theme.dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.08)) : "transparent"
                            scale: ctlMa.pressed ? 0.9 : 1
                            Behavior on scale { NumberAnimation { duration: 100 } }
                            Icon {
                                anchors.centerIn: parent
                                width: modelData.big ? 22 : 20; height: width
                                name: modelData.big ? (page.np.playing ? "pause" : "play") : modelData.icon
                                color: modelData.big ? (Theme.dark ? "#000000" : "#ffffff") : Theme.ink
                            }
                        }
                        MouseArea { id: ctlMa; anchors.fill: parent; anchors.margins: -4
                                    onClicked: ori.run(modelData.cmd, {}) }
                    }
                }
            }
        }

        // Up next: a running Focus round, else your next event, else your next alarm.
        Card {
            width: 320
            tint: page.focusOn ? "#3a9a5e" : page.nextEvent ? "#e0594f" : "#7b5ce0"
            kind: page.focusOn ? "check" : page.nextEvent ? "cal" : "icon"
            iconName: "alarm"
            heading: "UP NEXT"
            value: page.focusOn ? (function() {
                       var sec = Math.ceil(Math.max(0, (ori.focus.endsAt || 0) - page.now.getTime()) / 1000)
                       return Math.floor(sec / 60) + ":" + ("0" + sec % 60).slice(-2) })()
                 : page.nextEvent ? (page.nextEvent.time || "Today")
                 : page.nextAlarm ? page.nextAlarm.time : "Nothing"
            sub: page.focusOn ? (ori.focus.name || "Focus")
               : page.nextEvent ? page.nextEvent.title
               : page.nextAlarm ? "Alarm · " + (page.nextAlarm.label || page.nextAlarm.repeat || "") : "Free time"
            onTapped: ori.go(page.focusOn ? "focus" : page.nextEvent ? "calendar" : "alarms")
        }

        // Your next bus (once buses are set up), otherwise the weather.
        Card {
            width: 290
            readonly property var bus: ori.buses && ori.buses.services && ori.buses.services.length ? ori.buses.services[0] : null
            tint: page.busPlace ? "#3f6fe0" : "#2f8fd6"
            kind: page.busPlace ? "bus" : "icon"
            iconName: ori.weather.icon || "cloud"
            heading: page.busPlace ? "NEXT BUS" : "WEATHER"
            value: page.busPlace ? (bus ? (bus.eta === 0 ? "Arriving" : bus.eta + " min") : "--")
                 : (ori.weather.temp !== undefined ? ori.weather.temp + "°" : "--")
            sub: page.busPlace ? ((bus ? bus.no + " · " : "") + page.busPlace.name)
               : (ori.weather.rain !== undefined && ori.weather.rain >= 40 ? "Rain " + ori.weather.rain + "% today"
                  : (ori.weather.label || ""))
            onTapped: ori.go(page.busPlace ? "buses" : "clock")
        }
    }

    // A wide, simple card: coloured icon, a small heading, a big value and a line under it.
    component Card: Item {
        id: c
        signal tapped()
        property string kind: "icon"       // icon | cal | check | bus
        property string iconName: ""
        property color tint: "#3f6fe0"
        property string heading: ""
        property string value: ""
        property string sub: ""
        height: 108
        scale: cma.pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 140 } }
        Glass { anchors.fill: parent; radius: 28 }
        Rectangle {
            id: cIcon
            x: 16; anchors.verticalCenter: parent.verticalCenter
            width: 52; height: 52; radius: 26
            color: Qt.rgba(c.tint.r, c.tint.g, c.tint.b, Theme.dark ? 0.28 : 0.16)
            Icon { anchors.centerIn: parent; width: 26; height: 26; visible: c.kind === "icon"; name: c.iconName
                   color: Theme.dark ? Qt.lighter(c.tint, 1.35) : Qt.darker(c.tint, 1.2) }
            Canvas {
                anchors.centerIn: parent; width: 26; height: 26; visible: c.kind !== "icon"
                property color ink: Theme.dark ? Qt.lighter(c.tint, 1.35) : Qt.darker(c.tint, 1.2)
                property string k: c.kind
                onInkChanged: requestPaint()
                onKChanged: requestPaint()
                onPaint: {
                    var g = getContext("2d"); g.reset(); g.scale(width / 24, height / 24)
                    g.strokeStyle = ink; g.lineWidth = 2.1; g.lineCap = "round"; g.lineJoin = "round"; g.beginPath()
                    if (k === "check") { g.arc(12, 12, 8.5, 0, Math.PI * 2); g.moveTo(8.5, 12.2); g.lineTo(10.9, 14.6); g.lineTo(15.5, 9.6) }
                    else if (k === "bus") { g.rect(4, 3, 16, 15); g.moveTo(4, 11); g.lineTo(20, 11); g.moveTo(8, 18); g.lineTo(8, 21); g.moveTo(16, 18); g.lineTo(16, 21) }
                    else { g.rect(3.5, 5, 17, 15); g.moveTo(3.5, 10); g.lineTo(20.5, 10); g.moveTo(8, 3); g.lineTo(8, 7); g.moveTo(16, 3); g.lineTo(16, 7) }
                    g.stroke()
                }
            }
        }
        Column {
            anchors.left: cIcon.right; anchors.leftMargin: 14; anchors.right: parent.right; anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text { text: c.heading; font.family: Theme.uiFont; font.pixelSize: 12; font.weight: Font.Bold
                   font.letterSpacing: 1; color: Theme.muted }
            Text { width: parent.width; elide: Text.ElideRight; text: c.value
                   font.family: Theme.clockFont; font.pixelSize: 28; font.weight: Font.DemiBold; color: Theme.ink }
            Text { width: parent.width; elide: Text.ElideRight; text: c.sub
                   font.family: Theme.uiFont; font.pixelSize: 14; color: Theme.muted }
        }
        MouseArea { id: cma; anchors.fill: parent; onClicked: c.tapped() }
    }

    component Widget: Item {
        id: w
        signal tapped()
        default property alias content: inner.data
        height: 108
        scale: wma.pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 140 } }
        Glass { anchors.fill: parent; radius: 26 }
        // Under the content, so buttons inside (play, skip) get their own taps.
        MouseArea { id: wma; anchors.fill: parent; onClicked: w.tapped() }
        Item { id: inner; anchors.fill: parent }
    }

    // Vertical swipe changes the palette; long press opens the clock face editor.
    MouseArea {
        anchors.fill: parent
        z: -1
        property real startY
        onPressed: function(m) { startY = m.y }
        onReleased: function(m) { if (Math.abs(m.y - startY) > 120) page.cyclePalette(m.y < startY ? 1 : -1) }
        onPressAndHold: page.openCustomiser()
    }

    // ---------------- clock face editor ----------------
    function openCustomiser() {
        if (sheetLoader.status === Loader.Error) { ori.run("ui.theme", { mode: "toggle" }); return }
        sheetLoader.active = true
        if (sheetLoader.item) sheetLoader.item.open = true
    }
    Loader {
        id: sheetLoader
        anchors.fill: parent
        z: 50
        active: false
        source: "ClockFaceSheet.qml"
        onLoaded: item.open = true
        onStatusChanged: if (status === Loader.Error) console.warn("clock face editor unavailable")
    }
    Connections {
        target: ori
        function onCustomiseClock() { page.openCustomiser() }
    }
    onVisibleChanged: if (!visible && sheetLoader.item) sheetLoader.item.open = false

    component Digit: Item {
        id: d
        property string value: "0"
        property color tint: "#1d7fe6"
        property int phase: 0                    // so the digits bob out of step
        readonly property real sz: ori.clockSize * ((ori.clockFace && ori.clockFace.size) || 1)
        // (an inline component can't see `page`, so it reads the settings itself)
        readonly property bool motion: !ori.clockFace || ori.clockFace.motion !== false
        property real bold: (Theme.clockFont === "Fredoka" || Theme.clockFont === "Nunito") ? ori.clockWeight : 0     // extra thickness in px
        property bool glass: false               // frosted-glass look (GlassFace.qml)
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
            layer.effect: d.glass ? glassFx : null
            transform: Translate { id: bob }
            Component {
                id: glassFx
                Item {
                    id: fx
                    property var source: null      // the digit's shape, handed over by the layer
                    Loader {
                        anchors.fill: parent
                        source: "GlassLens.qml"          // real glass (shader); GlassFace.qml if that can't load
                        onLoaded: item.shape = Qt.binding(function() { return fx.source })
                        onStatusChanged: if (status === Loader.Error && String(source).indexOf("GlassLens") >= 0) source = "GlassFace.qml"
                    }
                }
            }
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
                    font.weight: Theme.clockFont === "Nunito" || Theme.clockFont === "Inter" ? Font.Black
                               : Theme.clockFont === "Fredoka" ? Font.Bold : Font.Normal
                    color: d.tint
                    Behavior on color { ColorAnimation { duration: 700 } }
                }
            }
        }

        // Gentle float, like bubbles. Out of step per digit.
        SequentialAnimation {
            running: d.visible && d.motion; loops: Animation.Infinite
            PauseAnimation { duration: d.phase }
            SequentialAnimation {
                loops: Animation.Infinite
                NumberAnimation { target: bob; property: "y"; to: -d.sz * 0.012; duration: 2600; easing.type: Easing.InOutSine }
                NumberAnimation { target: bob; property: "y"; to: d.sz * 0.012; duration: 2600; easing.type: Easing.InOutSine }
            }
        }

        // A squishy pop whenever the digit changes.
        onValueChanged: if (d.motion) pop.restart()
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

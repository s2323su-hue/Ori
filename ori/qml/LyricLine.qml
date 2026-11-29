import QtQuick
import "."

// One lyric line. Each line rolls its own dice: entrance, drift, exit,
// alignment, tilt, case, typeface, and one emphasised word.
Item {
    id: line
    anchors.fill: parent

    property string text: ""
    property real chaos: 1.0          // 0 = calm, 1 = playful, 1.5 = wild
    property real lineSeconds: 3.2
    property bool exiting: false

    // ---- dice ----
    function rnd(a, b) { return a + Math.random() * (b - a) }
    function pick(list) { return list[Math.floor(Math.random() * list.length)] }
    function chance(p) { return Math.random() < p * Math.min(1.5, chaos) }

    readonly property var entrances: ["scatter", "drop", "rise", "spin", "zoom", "slide", "pop"]
    readonly property var exits: ["fly", "fall", "shrink", "blow", "sideways"]

    property string entrance: pick(entrances)
    property string exitStyle: pick(exits)
    property string align: chaos < 0.3 ? "center" : pick(["center", "center", "left", "right"])
    property bool serif: chance(0.22)
    property bool upper: !serif && chance(0.20)
    property real tilt: rnd(-3.5, 3.5) * chaos
    property color accent: pick(Theme.lyricAccents)
    property int emphasis: rollEmphasis(words)
    property bool reversed: Math.random() < 0.3
    property real speed: rnd(0.85, 1.15)

    readonly property var words: {
        var t = upper ? text.toUpperCase() : text
        return t.split(/\s+/).filter(function(w) { return w.length > 0 })
    }
    readonly property real fontSize: {
        var n = text.length
        return n <= 14 ? 124 : n <= 26 ? 104 : n <= 40 ? 86 : n <= 60 ? 70 : 58
    }

    // ---- word layout: wrap into centred / left / right rows ----
    FontMetrics { id: fm; font.family: line.serif ? Theme.serifFont : Theme.uiFont; font.pixelSize: line.fontSize; font.weight: Font.Black }
    FontMetrics { id: fmSerif; font.family: Theme.serifFont; font.italic: true; font.pixelSize: line.fontSize * 1.08 }

    readonly property real maxWidth: width - 180
    readonly property var rows: {
        var out = [[]], used = 0, space = fm.advanceWidth(" ")
        for (var i = 0; i < words.length; i++) {
            var isEm = i === emphasis
            var w = (isEm ? fmSerif : fm).advanceWidth(words[i])
            if (out[out.length - 1].length > 0 && used + space + w > maxWidth) { out.push([]); used = 0 }
            used += (out[out.length - 1].length ? space : 0) + w
            out[out.length - 1].push(i)
        }
        return out
    }

    function rollEmphasis(ws) {
        if (ws.length < 2 || !chance(0.7)) return -1
        // Prefer a longer word to emphasise.
        var best = 0
        for (var i = 0; i < ws.length; i++)
            if (ws[i].length > ws[best].length || (ws[i].length === ws[best].length && Math.random() < 0.5)) best = i
        return Math.random() < 0.65 ? best : Math.floor(Math.random() * ws.length)
    }

    Component.onCompleted: {
        drift.start()
    }

    // ---- the whole line slowly drifts while it's on screen ----
    Item {
        id: holder
        anchors.fill: parent
        rotation: line.tilt
        transform: Translate { id: driftT }

        Column {
            id: column
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: line.rnd(-40, 40) * line.chaos
            x: line.align === "left" ? 90 : line.align === "right" ? parent.width - width - 90 : (parent.width - width) / 2
            spacing: -line.fontSize * 0.12
            // a single very long word can be wider than the screen: shrink to fit
            scale: Math.min(1, line.maxWidth / Math.max(1, width))

            Repeater {
                model: line.rows
                delegate: Row {
                    id: rowItem
                    required property var modelData
                    required property int index
                    spacing: fm.advanceWidth(" ")
                    anchors.left: line.align === "left" ? parent.left : undefined
                    anchors.right: line.align === "right" ? parent.right : undefined
                    anchors.horizontalCenter: line.align === "center" ? parent.horizontalCenter : undefined

                    Repeater {
                        model: rowItem.modelData
                        delegate: Item {
                        id: w
                        required property int modelData
                        readonly property int wordIndex: modelData
                        readonly property bool em: wordIndex === line.emphasis
                        readonly property int order: line.reversed ? line.words.length - 1 - wordIndex : wordIndex
                        width: label.implicitWidth
                        height: label.implicitHeight * 0.86

                        Text {
                            id: label
                            anchors.centerIn: parent
                            text: line.words[w.wordIndex] || ""
                            font.family: (w.em || line.serif) ? Theme.serifFont : Theme.uiFont
                            font.italic: w.em || line.serif
                            font.weight: (w.em || line.serif) ? Font.Normal : Font.Black
                            font.pixelSize: w.em ? line.fontSize * 1.08 : line.fontSize
                            font.letterSpacing: (w.em || line.serif) ? 0 : -line.fontSize * 0.03
                            color: w.em ? line.accent : Theme.ink
                        }

                        transform: [
                            Translate { id: t; x: 0; y: 0 },
                            Rotation { id: r; origin.x: w.width / 2; origin.y: w.height / 2; angle: 0 },
                            Scale { id: s; origin.x: w.width / 2; origin.y: w.height / 2; xScale: 1; yScale: 1 }
                        ]
                        opacity: 0

                        // Starting pose for each entrance style.
                        function startPose() {
                            var c = line.chaos, R = line.rnd, side = (line.align === "right") ? 1 : -1
                            switch (line.entrance) {
                            case "scatter": return { x: R(-260, 260) * c, y: R(-200, 200) * c, r: R(-50, 50) * c, s: R(0.3, 0.7), ease: Easing.OutBack, dur: 700 }
                            case "drop":    return { x: R(-20, 20), y: -R(260, 420), r: R(-14, 14) * c, s: 1, ease: Easing.OutBounce, dur: 900 }
                            case "rise":    return { x: 0, y: R(140, 240), r: 0, s: 0.9, ease: Easing.OutCubic, dur: 650 }
                            case "spin":    return { x: 0, y: 0, r: (Math.random() < 0.5 ? -1 : 1) * R(120, 200) * c, s: 0.2, ease: Easing.OutBack, dur: 800 }
                            case "zoom":    return { x: 0, y: 0, r: 0, s: R(2.0, 2.8), ease: Easing.OutExpo, dur: 650 }
                            case "slide":   return { x: side * R(360, 520), y: 0, r: side * -6 * c, s: 1, ease: Easing.OutQuint, dur: 700 }
                            default:        return { x: 0, y: 0, r: R(-12, 12) * c, s: 0.0, ease: Easing.OutElastic, dur: 1000 }   // pop
                            }
                        }
                        function endPose() {
                            var c = line.chaos, R = line.rnd
                            switch (line.exitStyle) {
                            case "fly":      return { x: R(-60, 60), y: -R(300, 460), r: R(-20, 20) * c, s: 0.9, o: 0 }
                            case "fall":     return { x: R(-40, 40), y: R(420, 620), r: R(-35, 35) * c, s: 1, o: 0 }
                            case "shrink":   return { x: 0, y: 0, r: 0, s: 0.4, o: 0 }
                            case "blow":     return { x: R(500, 900) * (Math.random() < 0.5 ? -1 : 1), y: R(-200, 200), r: R(-90, 90) * c, s: 0.6, o: 0 }
                            default:         return { x: (Math.random() < 0.5 ? -1 : 1) * R(600, 800), y: 0, r: 0, s: 1, o: 0 }   // sideways
                            }
                        }

                        Component.onCompleted: {
                            var p = startPose()
                            t.x = p.x; t.y = p.y; r.angle = p.r; s.xScale = p.s; s.yScale = p.s
                            enterAnim.easingType = p.ease
                            enterAnim.dur = p.dur * line.speed
                            enterAnim.delay = order * line.rnd(55, 115) * line.speed + (line.entrance === "scatter" ? line.rnd(0, 120) : 0)
                            enterAnim.start()
                        }

                        SequentialAnimation {
                            id: enterAnim
                            property int easingType: Easing.OutBack
                            property real dur: 700
                            property real delay: 0
                            PauseAnimation { duration: enterAnim.delay }
                            ParallelAnimation {
                                NumberAnimation { target: w; property: "opacity"; to: 1; duration: enterAnim.dur * 0.5; easing.type: Easing.OutCubic }
                                NumberAnimation { target: t; property: "x"; to: 0; duration: enterAnim.dur; easing.type: enterAnim.easingType }
                                NumberAnimation { target: t; property: "y"; to: 0; duration: enterAnim.dur; easing.type: enterAnim.easingType }
                                NumberAnimation { target: r; property: "angle"; to: 0; duration: enterAnim.dur; easing.type: enterAnim.easingType }
                                NumberAnimation { target: s; property: "xScale"; to: 1; duration: enterAnim.dur; easing.type: enterAnim.easingType }
                                NumberAnimation { target: s; property: "yScale"; to: 1; duration: enterAnim.dur; easing.type: enterAnim.easingType }
                            }
                            ScriptAction { script: { if (w.em) wiggle.start() } }
                        }

                        // The emphasised word keeps wiggling a little.
                        SequentialAnimation {
                            id: wiggle
                            loops: Animation.Infinite
                            NumberAnimation { target: r; property: "angle"; to: 4 * line.chaos; duration: 260; easing.type: Easing.InOutSine }
                            NumberAnimation { target: r; property: "angle"; to: -4 * line.chaos; duration: 520; easing.type: Easing.InOutSine }
                            NumberAnimation { target: r; property: "angle"; to: 0; duration: 260; easing.type: Easing.InOutSine }
                            PauseAnimation { duration: 900 }
                        }

                        Connections {
                            target: line
                            function onExitAll() {
                                enterAnim.stop(); wiggle.stop()
                                var e = w.endPose()
                                exitAnim.ex = e.x; exitAnim.ey = e.y; exitAnim.er = e.r; exitAnim.es = e.s
                                exitAnim.delay = w.order * line.rnd(20, 50)
                                exitAnim.start()
                            }
                        }
                        SequentialAnimation {
                            id: exitAnim
                            property real ex: 0; property real ey: 0; property real er: 0; property real es: 1; property real delay: 0
                            PauseAnimation { duration: exitAnim.delay }
                            ParallelAnimation {
                                NumberAnimation { target: w; property: "opacity"; to: 0; duration: 520; easing.type: Easing.InCubic }
                                NumberAnimation { target: t; property: "x"; to: exitAnim.ex; duration: 620; easing.type: Easing.InCubic }
                                NumberAnimation { target: t; property: "y"; to: exitAnim.ey; duration: 620; easing.type: Easing.InCubic }
                                NumberAnimation { target: r; property: "angle"; to: exitAnim.er; duration: 620; easing.type: Easing.InCubic }
                                NumberAnimation { target: s; property: "xScale"; to: exitAnim.es; duration: 620; easing.type: Easing.InCubic }
                                NumberAnimation { target: s; property: "yScale"; to: exitAnim.es; duration: 620; easing.type: Easing.InCubic }
                            }
                        }
                        }
                    }
                }
            }
        }
    }

    ParallelAnimation {
        id: drift
        NumberAnimation { target: driftT; property: "x"; to: line.rnd(-30, 30) * line.chaos; duration: line.lineSeconds * 1600; easing.type: Easing.InOutSine }
        NumberAnimation { target: driftT; property: "y"; to: line.rnd(-24, 24) * line.chaos; duration: line.lineSeconds * 1600; easing.type: Easing.InOutSine }
        NumberAnimation { target: holder; property: "rotation"; to: line.tilt + line.rnd(-1.5, 1.5) * line.chaos; duration: line.lineSeconds * 1600; easing.type: Easing.InOutSine }
    }

    // Called by LyricsPage when the next line arrives.
    signal exitAll()
    function leave() {
        if (exiting) return
        exiting = true
        exitAll()
        destroyTimer.start()
    }
    Timer { id: destroyTimer; interval: 1100; onTriggered: line.destroy() }
}

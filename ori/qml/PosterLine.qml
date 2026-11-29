import QtQuick
import "."

// One lyric line, MorningBlues style: Playful's typefaces (chosen per line), rows stacked and
// sized to the same width like a poster, white with a thick dark outline (or plain
// ink on a light screen). Layouts: stack, split (top + bottom), corner, plain.
Item {
    id: line
    anchors.fill: parent
    property string text: ""
    property string layout: "stack"
    property bool exiting: false
    // collage layout: where this piece lands, how wide, how tilted, and how old it is
    property real px: 0
    property real py: 0
    property real pieceW: 420
    property real tilt: 0
    property int age: 0
    property bool accentFill: false
    property int accentIdx: 0
    readonly property bool collage: layout === "collage"
    readonly property bool outlined: layout !== "plain"
    readonly property bool echo: !collage && (layout === "plain" || (layout === "stack" && echoRoll < 0.25))
    readonly property real echoRoll: Math.random()
    readonly property bool leftAligned: Math.random() < 0.4
    readonly property real fillScale: 0.9 + Math.random() * 0.1

    // ---- Playful's motion: each line rolls its own entrance, exit, drift and one
    //      emphasised word that wiggles ----
    property real chaos: 1.0
    function rnd(a, b) { return a + Math.random() * (b - a) }
    function pick(list) { return list[Math.floor(Math.random() * list.length)] }
    readonly property string entrance: pick(["scatter", "drop", "rise", "spin", "zoom", "slide", "pop"])
    readonly property string exitStyle: pick(["fly", "fall", "shrink", "blow", "sideways"])
    readonly property bool reversed: Math.random() < 0.3
    readonly property real speed: rnd(0.85, 1.15)
    readonly property int emphasis: {
        if (words.length < 2 || Math.random() > 0.6) return -1
        var best = 0
        for (var i = 0; i < words.length; i++) if (words[i].length > words[best].length) best = i
        return Math.random() < 0.65 ? best : Math.floor(Math.random() * words.length)
    }
    readonly property color emphasisColor: pick(Theme.lyricAccents)
    // running word number across rows, so words come in one after another
    function wordSeq(rowIndex, wordIndex) {
        var n = 0
        for (var i = 0; i < rowIndex && i < rows.length; i++) n += rows[i].split(" ").length
        return n + wordIndex
    }

    readonly property color fill: collage && accentFill ? Theme.lyricAccents[accentIdx % Theme.lyricAccents.length]
                                 : outlined ? "#ffffff" : Theme.ink
    readonly property color edge: Theme.red ? "#3a0805" : "#121216"

    // ---- split the line into balanced rows ----
    // Playful's typefaces, chosen per line: bold rounded sans, the same in capitals,
    // or an italic serif. An emphasised word is always the serif italic in colour.
    readonly property string face: { var d = Math.random(); return d < 0.22 ? "serif" : d < 0.45 ? "upper" : "sans" }
    readonly property string family: face === "serif" ? Theme.serifFont : Theme.uiFont
    readonly property bool italic: face === "serif"
    readonly property int weight: face === "serif" ? Font.Normal : Font.Black
    readonly property real tracking: face === "serif" ? 0 : -0.03      // letter spacing, as a share of the size
    readonly property var words: (face === "upper" ? text.toUpperCase() : text).split(/\s+/).filter(function(w) { return w.length })
    readonly property var rows: {
        var n = words.length, chars = text.length
        var want = layout === "collage" ? (chars <= 12 ? 1 : chars <= 28 ? 2 : 3)
                 : layout === "corner" ? Math.max(2, Math.ceil(chars / 10))
                 : chars <= 12 ? 1 : chars <= 30 ? 2 : chars <= 48 ? 3 : 4
        want = Math.max(1, Math.min(want, 4, n))
        // Try every way of cutting the words into `want` rows; keep the most even one.
        var target = chars / want, best = null, bestCost = 1e9
        function len(a, b) { var t = 0; for (var k = a; k < b; k++) t += words[k].length + (k > a ? 1 : 0); return t }
        function walk(start, left, cuts, cost) {
            if (cost >= bestCost) return
            if (left === 1) {
                var c = cost + Math.pow(len(start, n) - target, 2)
                if (c < bestCost) { bestCost = c; best = cuts.concat([n]) }
                return
            }
            for (var e = start + 1; e <= n - left + 1; e++)
                walk(e, left - 1, cuts.concat([e]), cost + Math.pow(len(start, e) - target, 2))
        }
        walk(0, want, [], 0)
        var out = [], prev = 0
        for (var i = 0; i < best.length; i++) { out.push(words.slice(prev, best[i]).join(" ")); prev = best[i] }
        return out
    }

    // ---- where the block goes ----
    readonly property real blockW: collage ? pieceW
                                 : layout === "split" ? width * 0.62
                                 : layout === "corner" ? Math.min(380, width * 0.32)
                                 : layout === "plain" ? Math.min(560, width * 0.46)
                                 : Math.min(640, width * 0.52)
    FontMetrics { id: fm; font.family: line.family; font.italic: line.italic; font.weight: line.weight
                  font.pixelSize: 100; font.letterSpacing: line.tracking * 100 }
    FontMetrics { id: fmEm; font.family: Theme.serifFont; font.italic: true; font.pixelSize: 108 }
    readonly property real emAscent100: fmEm.ascent
    // Letter shapes measured at 100 px; rows scale these to their own size. (Measuring
    // at the row's size went stale: the size isn't known yet when a row is created.)
    function tight100(t) { return fm.tightBoundingRect(t && t.length ? t : "A") }
    readonly property real ascent100: fm.ascent
    readonly property real space100: fm.advanceWidth(" ")
    function sizeFor(row) {
        var adv = Math.max(1, fm.advanceWidth(row))
        var max = layout === "collage" ? 96 : layout === "corner" ? 84 : 132
        return Math.max(40, Math.min(max, 100 * blockW / adv))
    }
    // "plain" uses one size for every row, like normal text.
    readonly property real plainSize: {
        var s = 999
        for (var i = 0; i < rows.length; i++) s = Math.min(s, sizeFor(rows[i]))
        return Math.min(s, 72)
    }

    Column {
        id: topBlock
        width: line.blockW
        spacing: 6
        transform: Translate { id: drift }
        rotation: line.collage ? line.tilt : 0
        scale: line.collage ? Math.max(0.8, 1 - line.age * 0.08) : 1
        Behavior on scale { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
        x: line.collage ? Math.max(30, Math.min(line.width - width - 30, line.px))
           : line.layout === "corner" ? 64
           : line.layout === "plain" || line.leftAligned ? Math.max(70, (line.width - width) * 0.22)
           : (line.width - width) / 2
        y: line.collage ? Math.max(20, Math.min(line.height - height - 20, line.py))
           : line.layout === "split" ? 36
           : line.layout === "corner" ? line.height - height - 70
           : (line.height - height) / 2 - 10
        Repeater {
            model: line.layout === "split" ? line.rows.slice(0, Math.ceil(line.rows.length / 2)) : line.rows
            delegate: PosterRow { required property string modelData; required property int index
                                  host: line; row: modelData; order: index }
        }
    }
    // second half of a "split" line sits at the bottom
    Column {
        width: line.blockW
        visible: line.layout === "split" && line.rows.length > 1
        x: (line.width - width) / 2
        y: line.height - height - 40
        Repeater {
            model: line.layout === "split" ? line.rows.slice(Math.ceil(line.rows.length / 2)) : []
            delegate: PosterRow { required property string modelData; required property int index
                                  host: line; row: modelData; order: index + Math.ceil(line.rows.length / 2) }
        }
    }

    // ---- curved echo of the line, slowly turning (like the ring around a speaker) ----
    Item {
        id: ring
        visible: line.echo
        width: 230; height: 230
        x: line.width - width - 70; y: line.height - height - 40
        opacity: 0
        readonly property string ringText: {
            var t = line.text.toLowerCase() + "  •  "
            while (t.length < 46) t += t
            return t.substring(0, 52)
        }
        Repeater {
            model: ring.ringText.length
            Text {
                required property int index
                readonly property real a: index / ring.ringText.length * Math.PI * 2
                text: ring.ringText.charAt(index)
                font.family: Theme.uiFont; font.pixelSize: 19; font.weight: Font.Bold
                color: line.outlined ? "#ffffff" : Theme.ink
                x: ring.width / 2 + Math.cos(a - Math.PI / 2) * 100 - width / 2
                y: ring.height / 2 + Math.sin(a - Math.PI / 2) * 100 - height / 2
                rotation: a * 180 / Math.PI
            }
        }
        RotationAnimation on rotation { from: 0; to: -360; duration: 26000; loops: Animation.Infinite; running: ring.visible }
        NumberAnimation on opacity { to: 0.75; duration: 900; running: ring.visible }
    }

    // the whole line drifts a little while it's up
    Component.onCompleted: driftAnim.start()
    ParallelAnimation {
        id: driftAnim
        NumberAnimation { target: drift; property: "x"; to: line.rnd(-26, 26) * line.chaos; duration: 5200; easing.type: Easing.InOutSine }
        NumberAnimation { target: drift; property: "y"; to: line.rnd(-18, 18) * line.chaos; duration: 5200; easing.type: Easing.InOutSine }
    }

    // collage: older pieces fade back
    opacity: collage ? (age === 0 ? 1 : age === 1 ? 0.45 : 0.18) : 1
    Behavior on opacity { NumberAnimation { duration: 700 } }

    // ---- leaving ----
    signal exitAll()
    function leave() {
        if (exiting) return
        exiting = true
        exitAll()
        ringOut.start()
        gone.start()
    }
    NumberAnimation { id: ringOut; target: ring; property: "opacity"; to: 0; duration: 300 }
    Timer { id: gone; interval: 900; onTriggered: line.destroy() }

    // ================= one row of the poster =================
    // A row is sized to fill the block width; each word in it is its own outlined
    // piece that springs in (and flies out) on its own, like Playful.
    component PosterRow: Item {
        id: r
        property var host: null        // the PosterLine (inline components can't see its id)
        property string row: ""
        property int order: 0
        readonly property var ws: row.split(" ")
        readonly property real size: r.host.layout === "plain" ? r.host.plainSize : r.host.sizeFor(row) * r.host.fillScale
        readonly property real stroke: Math.max(2, size * (r.host.face === "serif" ? 0.022 : 0.034))
        FontMetrics { id: rfm; font.family: r.host.family; font.italic: r.host.italic; font.weight: r.host.weight
                      font.pixelSize: r.size; font.letterSpacing: r.size * r.host.tracking }
        readonly property rect t100: r.host.tight100(row)
        readonly property real k: size / 100
        readonly property real glyphTop: (r.host.ascent100 + t100.y) * k     // Text top -> top of the capitals
        width: r.host.layout === "plain" ? Math.min(r.host.blockW, wordsRow.implicitWidth) : r.host.blockW
        height: t100.height * k + size * (r.host.layout === "plain" ? 0.16 : 0.1)
        readonly property real offsetX: r.host.layout === "plain" || r.host.leftAligned ? 0 : Math.max(0, (width - wordsRow.implicitWidth) / 2)

        Row {
            id: wordsRow
            x: r.offsetX
            // never wider than its slot (long words, the bigger emphasis word)
            transformOrigin: r.host.layout === "plain" || r.host.leftAligned ? Item.Left : Item.Center
            scale: Math.min(1, r.width / Math.max(1, implicitWidth))
            // a proper word gap (measured at 100 px and scaled; never tighter than ~a quarter em)
            spacing: Math.max(r.host.space100 * r.k, r.size * 0.24)
            Repeater {
                model: r.ws
                delegate: Item {
                    id: w
                    required property string modelData
                    required property int index
                    readonly property int seq: r.host.wordSeq(r.order, index)
                    readonly property bool em: seq === r.host.emphasis
                    readonly property real pad: r.stroke * 3 + 4
                    // emphasised word: serif italic, a touch bigger, sitting on the same baseline
                    readonly property font wf: w.em
                        ? Qt.font({ family: Theme.serifFont, italic: true, pixelSize: r.size * 1.08 })
                        : Qt.font({ family: r.host.family, italic: r.host.italic, weight: r.host.weight,
                                    pixelSize: r.size, letterSpacing: r.size * r.host.tracking })
                    readonly property real yOff: w.em ? (r.host.ascent100 - r.host.emAscent100) * r.k : 0
                    width: fillText.implicitWidth; height: r.height
                    opacity: 0
                    transform: [
                        Translate { id: t },
                        Rotation { id: rot; origin.x: w.width / 2; origin.y: w.height / 2 },
                        Scale { id: sc; origin.x: w.width / 2; origin.y: w.height / 2 }
                    ]
                    // the outlined word, drawn once into a padded layer
                    Item {
                        x: -w.pad; y: -w.pad
                        width: w.width + w.pad * 2; height: w.height + w.pad * 2
                        layer.enabled: true; layer.smooth: true
                        Text {
                            visible: r.host.outlined
                            x: w.pad + r.stroke * 1.6; y: w.pad - r.glyphTop + w.yOff + r.stroke * 1.6
                            text: w.modelData; font: w.wf; color: Qt.rgba(0, 0, 0, 0.3)
                        }
                        Repeater {
                            model: r.host.outlined ? 12 : 0
                            Text {
                                required property int index
                                readonly property real a: index * Math.PI * 2 / 12
                                x: w.pad + Math.cos(a) * r.stroke * (w.em ? 0.65 : 1); y: w.pad - r.glyphTop + w.yOff + Math.sin(a) * r.stroke * (w.em ? 0.65 : 1)
                                text: w.modelData; font: w.wf; color: r.host.edge
                            }
                        }
                        Text {
                            id: fillText
                            x: w.pad; y: w.pad - r.glyphTop + w.yOff
                            text: w.modelData; font: w.wf
                            color: w.em ? r.host.emphasisColor : r.host.fill
                        }
                    }

                    // ---- entrance: one of Playful's styles, word after word ----
                    function startPose() {
                        var c = r.host.chaos, R = r.host.rnd
                        switch (r.host.entrance) {
                        case "scatter": return { x: R(-240, 240) * c, y: R(-180, 180) * c, r: R(-45, 45) * c, s: R(0.3, 0.7), e: Easing.OutBack, d: 700 }
                        case "drop":    return { x: R(-16, 16), y: -R(240, 380), r: R(-12, 12) * c, s: 1, e: Easing.OutBounce, d: 880 }
                        case "rise":    return { x: 0, y: R(130, 220), r: 0, s: 0.9, e: Easing.OutCubic, d: 620 }
                        case "spin":    return { x: 0, y: 0, r: (Math.random() < 0.5 ? -1 : 1) * R(120, 200) * c, s: 0.2, e: Easing.OutBack, d: 780 }
                        case "zoom":    return { x: 0, y: 0, r: 0, s: R(2.0, 2.8), e: Easing.OutExpo, d: 620 }
                        case "slide":   return { x: (r.host.leftAligned ? -1 : 1) * R(340, 500), y: 0, r: 0, s: 1, e: Easing.OutQuint, d: 680 }
                        default:        return { x: 0, y: 0, r: R(-12, 12) * c, s: 0.0, e: Easing.OutElastic, d: 980 }   // pop
                        }
                    }
                    Component.onCompleted: {
                        var p = startPose()
                        t.x = p.x; t.y = p.y; rot.angle = p.r; sc.xScale = p.s; sc.yScale = p.s
                        var n = r.host.words.length
                        var order = r.host.reversed ? n - 1 - seq : seq
                        enter.easingType = p.e
                        enter.dur = p.d * r.host.speed
                        enter.delay = (r.host.collage ? 0 : 200) + order * r.host.rnd(55, 105) * r.host.speed
                        enter.start()
                    }
                    SequentialAnimation {
                        id: enter
                        property int easingType: Easing.OutBack
                        property real dur: 700
                        property real delay: 0
                        PauseAnimation { duration: enter.delay }
                        ParallelAnimation {
                            NumberAnimation { target: w; property: "opacity"; to: 1; duration: enter.dur * 0.45; easing.type: Easing.OutCubic }
                            NumberAnimation { target: t; property: "x"; to: 0; duration: enter.dur; easing.type: enter.easingType }
                            NumberAnimation { target: t; property: "y"; to: 0; duration: enter.dur; easing.type: enter.easingType }
                            NumberAnimation { target: rot; property: "angle"; to: 0; duration: enter.dur; easing.type: enter.easingType }
                            NumberAnimation { target: sc; property: "xScale"; to: 1; duration: enter.dur; easing.type: enter.easingType }
                            NumberAnimation { target: sc; property: "yScale"; to: 1; duration: enter.dur; easing.type: enter.easingType }
                        }
                        ScriptAction { script: { if (w.em) wiggle.start() } }
                    }
                    // the emphasised word keeps wiggling
                    SequentialAnimation {
                        id: wiggle
                        loops: Animation.Infinite
                        NumberAnimation { target: rot; property: "angle"; to: 4 * r.host.chaos; duration: 260; easing.type: Easing.InOutSine }
                        NumberAnimation { target: rot; property: "angle"; to: -4 * r.host.chaos; duration: 520; easing.type: Easing.InOutSine }
                        NumberAnimation { target: rot; property: "angle"; to: 0; duration: 260; easing.type: Easing.InOutSine }
                        PauseAnimation { duration: 900 }
                    }

                    // ---- exit: one of Playful's styles ----
                    Connections {
                        target: r.host
                        function onExitAll() {
                            enter.stop(); wiggle.stop()
                            var c = r.host.chaos, R = r.host.rnd, e
                            switch (r.host.exitStyle) {
                            case "fly":    e = { x: R(-50, 50), y: -R(260, 420), r: R(-20, 20) * c, s: 0.9 }; break
                            case "fall":   e = { x: R(-40, 40), y: R(380, 560), r: R(-35, 35) * c, s: 1 }; break
                            case "shrink": e = { x: 0, y: 0, r: 0, s: 0.4 }; break
                            case "blow":   e = { x: R(480, 860) * (Math.random() < 0.5 ? -1 : 1), y: R(-180, 180), r: R(-90, 90) * c, s: 0.6 }; break
                            default:       e = { x: (Math.random() < 0.5 ? -1 : 1) * R(560, 760), y: 0, r: 0, s: 1 }
                            }
                            exitAnim.ex = e.x; exitAnim.ey = e.y; exitAnim.er = e.r; exitAnim.es = e.s
                            exitAnim.delay = w.seq * R(15, 40)
                            exitAnim.start()
                        }
                    }
                    SequentialAnimation {
                        id: exitAnim
                        property real ex: 0; property real ey: 0; property real er: 0; property real es: 1; property real delay: 0
                        PauseAnimation { duration: exitAnim.delay }
                        ParallelAnimation {
                            NumberAnimation { target: w; property: "opacity"; to: 0; duration: 420; easing.type: Easing.InCubic }
                            NumberAnimation { target: t; property: "x"; to: exitAnim.ex; duration: 480; easing.type: Easing.InCubic }
                            NumberAnimation { target: t; property: "y"; to: exitAnim.ey; duration: 480; easing.type: Easing.InCubic }
                            NumberAnimation { target: rot; property: "angle"; to: exitAnim.er; duration: 480; easing.type: Easing.InCubic }
                            NumberAnimation { target: sc; property: "xScale"; to: exitAnim.es; duration: 480; easing.type: Easing.InCubic }
                            NumberAnimation { target: sc; property: "yScale"; to: exitAnim.es; duration: 480; easing.type: Easing.InCubic }
                        }
                    }
                }
            }
        }
    }
}

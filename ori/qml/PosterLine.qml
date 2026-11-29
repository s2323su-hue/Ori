import QtQuick
import "."

// One lyric line, MorningBlues style: heavy condensed capitals, rows stacked and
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

    readonly property color fill: collage && accentFill ? Theme.lyricAccents[accentIdx % Theme.lyricAccents.length]
                                 : outlined ? "#ffffff" : Theme.ink
    readonly property color edge: Theme.red ? "#3a0805" : "#121216"

    // ---- split the line into balanced rows ----
    readonly property var words: text.toUpperCase().split(/\s+/).filter(function(w) { return w.length })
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
                                 : layout === "split" ? width * 0.84
                                 : layout === "corner" ? Math.min(460, width * 0.38)
                                 : layout === "plain" ? Math.min(640, width * 0.52)
                                 : Math.min(820, width * 0.66)
    FontMetrics { id: fm; font.family: Theme.posterFont; font.pixelSize: 100 }
    function sizeFor(row) {
        var adv = Math.max(1, fm.advanceWidth(row))
        var max = layout === "collage" ? 150 : layout === "corner" ? 120 : 220
        return Math.max(46, Math.min(max, 100 * blockW / adv))
    }
    // "plain" uses one size for every row, like normal text.
    readonly property real plainSize: {
        var s = 999
        for (var i = 0; i < rows.length; i++) s = Math.min(s, sizeFor(rows[i]))
        return Math.min(s, 96)
    }

    Column {
        id: topBlock
        width: line.blockW
        spacing: 6
        rotation: line.collage ? line.tilt : 0
        scale: line.collage ? Math.max(0.72, 1 - line.age * 0.06) : 1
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
                                  host: line; row: modelData; order: index + 2 }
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

    // collage: older pieces fade back
    opacity: collage ? (age === 0 ? 1 : Math.max(0.16, 0.72 - age * 0.13)) : 1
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
    Timer { id: gone; interval: 400; onTriggered: line.destroy() }

    // ================= one row of the poster =================
    component PosterRow: Item {
        id: r
        property var host: null        // the PosterLine (inline components can't see its id)
        property string row: ""
        property int order: 0
        readonly property real size: r.host.layout === "plain" ? r.host.plainSize : r.host.sizeFor(row) * r.host.fillScale
        readonly property real stroke: Math.max(3, size * 0.045)
        width: r.host.layout === "plain" ? Math.min(r.host.blockW, glyphs.implicitWidth + stroke * 2) : r.host.blockW
        // Exact height of the letters themselves (capitals have no descenders), plus a
        // little air, so rows stack tightly and nothing is cut off.
        FontMetrics { id: rfm; font: glyphs.font }
        readonly property rect tight: rfm.tightBoundingRect(row.length ? row : "A")
        readonly property real glyphTop: rfm.ascent + tight.y        // from the Text's top edge to the top of the letters
        height: tight.height + size * (r.host.layout === "plain" ? 0.16 : 0.08)
        opacity: 0
        transform: Translate { id: shift; y: 34 }

        // Drawn into a layer with room on every side for the outline and shadow.
        Item {
            id: art
            readonly property real pad: r.stroke * 3 + 4
            x: -pad; y: -pad
            width: r.width + pad * 2; height: r.height + pad * 2
            layer.enabled: true
            layer.smooth: true
            // soft drop shadow
            Text {
                visible: r.host.outlined
                x: art.pad + r.offsetX + r.stroke * 1.6; y: art.pad - r.glyphTop + r.stroke * 1.6
                text: r.row; font: glyphs.font; color: Qt.rgba(0, 0, 0, 0.35)
            }
            // thick outline: the word stamped in a ring of dark copies
            Repeater {
                model: r.host.outlined ? 12 : 0
                Text {
                    required property int index
                    readonly property real a: index * Math.PI * 2 / 12
                    x: art.pad + r.offsetX + Math.cos(a) * r.stroke
                    y: art.pad - r.glyphTop + Math.sin(a) * r.stroke
                    text: r.row; font: glyphs.font; color: r.host.edge
                }
            }
            Text {
                id: glyphs
                x: art.pad + r.offsetX
                y: art.pad - r.glyphTop
                text: r.row
                font.family: Theme.posterFont
                font.pixelSize: r.size
                font.letterSpacing: r.host.layout === "plain" ? 0 : r.size * 0.01
                color: r.host.fill
            }
        }
        // centre rows that don't quite fill the width
        readonly property real offsetX: r.host.layout === "plain" || r.host.leftAligned ? 0 : Math.max(0, (width - glyphs.implicitWidth) / 2)

        Component.onCompleted: enter.start()
        SequentialAnimation {
            id: enter
            // wait for the previous line to clear (Stage), then rows follow one another
            PauseAnimation { duration: (r.host.collage ? 0 : 240) + r.order * 110 }
            ParallelAnimation {
                NumberAnimation { target: r; property: "opacity"; to: 1; duration: 320; easing.type: Easing.OutCubic }
                NumberAnimation { target: shift; property: "y"; to: 0; duration: 520; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
            }
        }
        Connections {
            target: r.host
            function onExitAll() {
                enter.stop()
                outAnim.start()
            }
        }
        ParallelAnimation {
            id: outAnim
            NumberAnimation { target: r; property: "opacity"; to: 0; duration: 170; easing.type: Easing.InQuad }
            NumberAnimation { target: shift; property: "y"; to: -40; duration: 200; easing.type: Easing.InQuad }
        }
    }
}

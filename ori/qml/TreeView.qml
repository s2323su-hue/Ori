import QtQuick
import "."

// A tree that grows with progress (0 = a seed in the ground, 1 = a full tree in
// flower). Drawn in code so it grows smoothly; `seed` makes every tree a little
// different. Used big on the Focus page and small in "today's forest".
Canvas {
    id: tree
    property real progress: 0          // 0..1
    property int seed: 1
    property bool swaying: false
    property bool showGround: true
    readonly property bool night: Theme.red
    renderStrategy: Canvas.Cooperative

    // shown progress eases toward the real one, so resets shrink smoothly
    property real shown: progress
    Behavior on shown { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
    onShownChanged: requestPaint()
    onSeedChanged: requestPaint()
    onWidthChanged: requestPaint()
    Connections { target: Theme; function onDarkChanged() { tree.requestPaint() } }

    // gentle sway from the base while growing
    transformOrigin: Item.Bottom
    SequentialAnimation on rotation {
        running: tree.swaying && tree.visible; loops: Animation.Infinite
        NumberAnimation { to: 1.4; duration: 2600; easing.type: Easing.InOutSine }
        NumberAnimation { to: -1.4; duration: 2600; easing.type: Easing.InOutSine }
    }
    onSwayingChanged: if (!swaying) rotation = 0

    function smooth(p, a, b) { var t = Math.max(0, Math.min(1, (p - a) / (b - a))); return t * t * (3 - 2 * t) }

    onPaint: {
        var g = getContext("2d")
        g.reset()
        var W = width, H = height, p = shown
        var rnd = (function(s) { return function() { s = (s * 16807) % 2147483647; return (s - 1) / 2147483646 } })(seed * 7919 + 13)

        var dark = Theme.dark
        var cTrunk = night ? "#7a1f18" : dark ? "#9a7457" : "#8b6548"
        var cLeafDark = night ? "#8f241c" : dark ? "#3f7a55" : "#4f9264"
        var cLeaf = night ? "#c8352b" : dark ? "#5c9e6e" : "#6db27d"
        var cLeafLight = night ? "#ff5a4c" : dark ? "#8cc79a" : "#9fd3a6"
        var cBloom = night ? "#ffb0a6" : "#f6a5b8"
        var cGround = night ? "#3a0a07" : dark ? "#2b2f2a" : "#d9d3c3"

        var groundY = H * 0.88
        var x0 = W / 2

        if (showGround) {
            g.fillStyle = cGround
            g.beginPath(); g.ellipse(W * 0.16, groundY - H * 0.035, W * 0.68, H * 0.09); g.fill()
        }

        // a seed until the round has really started
        if (p < 0.02) {
            g.fillStyle = cTrunk
            g.beginPath(); g.ellipse(x0 - W * 0.025, groundY - H * 0.035, W * 0.05, H * 0.035); g.fill()
            return
        }

        var e = 1 - Math.pow(1 - Math.min(1, p), 3)            // ease out
        var trunkH = H * (0.05 + 0.5 * e)
        var baseW = W * (0.012 + 0.05 * e)
        var y0 = groundY - H * 0.012
        var lean = (rnd() - 0.5) * W * 0.04 * e

        // trunk: tapered, a slight lean
        g.fillStyle = cTrunk
        g.beginPath()
        g.moveTo(x0 - baseW / 2, y0)
        g.quadraticCurveTo(x0 - baseW * 0.35 + lean * 0.3, y0 - trunkH * 0.55, x0 - baseW * 0.16 + lean, y0 - trunkH)
        g.lineTo(x0 + baseW * 0.16 + lean, y0 - trunkH)
        g.quadraticCurveTo(x0 + baseW * 0.35 + lean * 0.3, y0 - trunkH * 0.55, x0 + baseW / 2, y0)
        g.closePath(); g.fill()

        // branches
        var bp = smooth(p, 0.22, 0.7)
        var tips = []
        if (bp > 0) {
            g.strokeStyle = cTrunk
            g.lineCap = "round"
            var specs = [[0.52, -1, 0.20], [0.64, 1, 0.18], [0.78, -1, 0.12], [0.86, 1, 0.10]]
            for (var i = 0; i < specs.length; i++) {
                var t = specs[i][0], dir = specs[i][1], len = W * specs[i][2] * bp * (0.85 + rnd() * 0.3)
                var bx = x0 + lean * t, by = y0 - trunkH * t
                var ex = bx + dir * len, ey = by - len * (0.55 + rnd() * 0.25)
                g.lineWidth = Math.max(1.5, baseW * (0.42 - t * 0.2))
                g.beginPath(); g.moveTo(bx, by)
                g.quadraticCurveTo(bx + dir * len * 0.5, by - len * 0.05, ex, ey); g.stroke()
                tips.push([ex, ey])
            }
        }

        // sprout leaves while it's young
        var sp = 1 - smooth(p, 0.32, 0.46)
        if (sp > 0) {
            var tx = x0 + lean, ty = y0 - trunkH
            g.fillStyle = cLeaf
            for (var k = -1; k <= 1; k += 2) {
                g.save(); g.translate(tx, ty); g.rotate(k * 0.7)
                g.beginPath(); g.ellipse(k > 0 ? 0 : -W * 0.07 * sp, -W * 0.018 * sp, W * 0.07 * sp, W * 0.036 * sp); g.fill()
                g.restore()
            }
        }

        // foliage: soft clusters at the crown and branch tips, filling out as it grows
        var fp = smooth(p, 0.34, 1.0)
        if (fp > 0) {
            var crownX = x0 + lean, crownY = y0 - trunkH
            var blobs = [[crownX, crownY - W * 0.02, 0.17], [crownX - W * 0.09, crownY + W * 0.04, 0.13],
                         [crownX + W * 0.09, crownY + W * 0.03, 0.13], [crownX, crownY - W * 0.11, 0.12]]
            for (var j = 0; j < tips.length; j++) blobs.push([tips[j][0], tips[j][1], 0.09 + rnd() * 0.04])
            var layers = [[cLeafDark, W * 0.012, W * 0.018, 1.0], [cLeaf, 0, 0, 0.92], [cLeafLight, -W * 0.02, -W * 0.025, 0.45]]
            for (var L = 0; L < layers.length; L++) {
                g.fillStyle = layers[L][0]
                for (var b = 0; b < blobs.length; b++) {
                    var r = W * blobs[b][2] * fp * layers[L][3]
                    if (r < W * 0.012) continue        // no specks while the leaves are tiny
                    g.beginPath(); g.arc(blobs[b][0] + layers[L][1], blobs[b][1] + layers[L][2], r, 0, Math.PI * 2); g.fill()
                }
            }
            // blossoms right at the end
            var fl = smooth(p, 0.85, 1.0)
            if (fl > 0) {
                g.fillStyle = cBloom
                for (var f = 0; f < 9; f++) {
                    var bb = blobs[f % blobs.length]
                    var a = rnd() * Math.PI * 2, d = W * bb[2] * fp * 0.7 * rnd()
                    g.beginPath(); g.arc(bb[0] + Math.cos(a) * d, bb[1] + Math.sin(a) * d, W * 0.014 * fl, 0, Math.PI * 2); g.fill()
                }
            }
        }
    }
}

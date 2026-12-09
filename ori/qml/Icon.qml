import QtQuick
import "."

// Small vector icons drawn in code, so there are no image files to manage.
Canvas {
    id: c
    property string name: "play"
    property color color: Theme.ink
    property real stroke: 2.4
    implicitWidth: 28
    implicitHeight: 28
    onNameChanged: requestPaint()
    onColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    renderStrategy: Canvas.Cooperative

    onPaint: {
        var g = getContext("2d")
        var w = width, h = height, s = Math.min(w, h)
        g.reset()
        g.fillStyle = color
        g.strokeStyle = color
        g.lineWidth = stroke * s / 28
        g.lineCap = "round"
        g.lineJoin = "round"
        function tri(x, y, sz) { g.beginPath(); g.moveTo(x, y - sz / 2); g.lineTo(x + sz * 0.87, y); g.lineTo(x, y + sz / 2); g.closePath(); g.fill() }
        function bar(x, y, bw, bh) { g.beginPath(); g.roundedRect(x, y, bw, bh, bw / 3, bw / 3); g.fill() }
        var cx = w / 2, cy = h / 2
        switch (name) {
        case "play": tri(cx - s * 0.26, cy, s * 0.68); break
        case "pause": bar(cx - s * 0.28, cy - s * 0.32, s * 0.18, s * 0.64); bar(cx + s * 0.10, cy - s * 0.32, s * 0.18, s * 0.64); break
        case "next": tri(cx - s * 0.36, cy, s * 0.46); tri(cx - s * 0.02, cy, s * 0.46); bar(cx + s * 0.36, cy - s * 0.23, s * 0.09, s * 0.46); break
        case "prev":
            g.translate(w, 0); g.scale(-1, 1)
            tri(cx - s * 0.36, cy, s * 0.46); tri(cx - s * 0.02, cy, s * 0.46); bar(cx + s * 0.36, cy - s * 0.23, s * 0.09, s * 0.46); break
        case "sun":
            g.beginPath(); g.arc(cx, cy, s * 0.18, 0, Math.PI * 2); g.fill()
            for (var i = 0; i < 8; i++) {
                var a = i * Math.PI / 4
                g.beginPath(); g.moveTo(cx + Math.cos(a) * s * 0.30, cy + Math.sin(a) * s * 0.30)
                g.lineTo(cx + Math.cos(a) * s * 0.42, cy + Math.sin(a) * s * 0.42); g.stroke()
            }
            break
        case "moon":
            g.beginPath(); g.arc(cx, cy, s * 0.34, 0, Math.PI * 2); g.fill()
            g.globalCompositeOperation = "destination-out"
            g.beginPath(); g.arc(cx + s * 0.16, cy - s * 0.12, s * 0.28, 0, Math.PI * 2); g.fill()
            break
        case "cloud": case "cloud-sun": case "fog": case "rain": case "storm":
            if (name === "cloud-sun") {
                g.beginPath(); g.arc(cx + s * 0.14, cy - s * 0.14, s * 0.16, 0, Math.PI * 2); g.fill()
                g.fillStyle = color
            }
            g.beginPath()
            g.arc(cx - s * 0.14, cy + s * 0.02, s * 0.16, Math.PI * 0.5, Math.PI * 1.5)
            g.arc(cx + s * 0.02, cy - s * 0.06, s * 0.20, Math.PI, Math.PI * 1.95)
            g.arc(cx + s * 0.20, cy + s * 0.04, s * 0.14, Math.PI * 1.5, Math.PI * 0.5)
            g.closePath(); g.fill()
            if (name === "rain" || name === "storm") {
                for (var k = 0; k < 3; k++) {
                    g.beginPath(); g.moveTo(cx - s * 0.16 + k * s * 0.16, cy + s * 0.28)
                    g.lineTo(cx - s * 0.20 + k * s * 0.16, cy + s * 0.40); g.stroke()
                }
            }
            if (name === "fog") { g.beginPath(); g.moveTo(cx - s * 0.3, cy + s * 0.34); g.lineTo(cx + s * 0.3, cy + s * 0.34); g.stroke() }
            break
        case "bulb":
            g.beginPath(); g.arc(cx, cy - s * 0.08, s * 0.24, Math.PI * 0.8, Math.PI * 2.2); g.closePath(); g.stroke()
            g.beginPath(); g.moveTo(cx - s * 0.11, cy + s * 0.28); g.lineTo(cx + s * 0.11, cy + s * 0.28); g.stroke()
            g.beginPath(); g.moveTo(cx - s * 0.08, cy + s * 0.38); g.lineTo(cx + s * 0.08, cy + s * 0.38); g.stroke()
            break
        case "plug": case "switch": case "power":
            g.beginPath(); g.arc(cx, cy + s * 0.03, s * 0.30, -Math.PI * 0.32, Math.PI * 1.32); g.stroke()
            g.beginPath(); g.moveTo(cx, cy - s * 0.36); g.lineTo(cx, cy - s * 0.02); g.stroke()
            break
        case "mic":
            g.beginPath(); g.roundedRect(cx - s * 0.11, cy - s * 0.38, s * 0.22, s * 0.46, s * 0.11, s * 0.11); g.fill()
            g.beginPath(); g.arc(cx, cy - s * 0.06, s * 0.24, 0, Math.PI); g.stroke()
            g.beginPath(); g.moveTo(cx, cy + s * 0.18); g.lineTo(cx, cy + s * 0.36); g.stroke()
            break
        case "plus":
            g.beginPath(); g.moveTo(cx, cy - s * 0.3); g.lineTo(cx, cy + s * 0.3); g.moveTo(cx - s * 0.3, cy); g.lineTo(cx + s * 0.3, cy); g.stroke()
            break
        case "close":
            g.beginPath(); g.moveTo(cx - s * 0.25, cy - s * 0.25); g.lineTo(cx + s * 0.25, cy + s * 0.25)
            g.moveTo(cx + s * 0.25, cy - s * 0.25); g.lineTo(cx - s * 0.25, cy + s * 0.25); g.stroke()
            break
        case "note":       // ♪
            g.beginPath(); g.ellipse(cx - s * 0.30, cy + s * 0.14, s * 0.30, s * 0.22); g.fill()
            g.fillRect(cx - s * 0.03, cy - s * 0.38, s * 0.07, s * 0.62)
            g.beginPath(); g.moveTo(cx + s * 0.04, cy - s * 0.38)
            g.quadraticCurveTo(cx + s * 0.36, cy - s * 0.26, cx + s * 0.26, cy + s * 0.02)
            g.quadraticCurveTo(cx + s * 0.24, cy - s * 0.18, cx + s * 0.04, cy - s * 0.20); g.closePath(); g.fill()
            break
        case "notes":      // ♫
            g.beginPath(); g.ellipse(cx - s * 0.42, cy + s * 0.16, s * 0.26, s * 0.19); g.fill()
            g.beginPath(); g.ellipse(cx + s * 0.08, cy + s * 0.08, s * 0.26, s * 0.19); g.fill()
            g.fillRect(cx - s * 0.19, cy - s * 0.34, s * 0.06, s * 0.6)
            g.fillRect(cx + s * 0.31, cy - s * 0.42, s * 0.06, s * 0.6)
            g.beginPath(); g.moveTo(cx - s * 0.19, cy - s * 0.34); g.lineTo(cx + s * 0.37, cy - s * 0.42)
            g.lineTo(cx + s * 0.37, cy - s * 0.30); g.lineTo(cx - s * 0.19, cy - s * 0.22); g.closePath(); g.fill()
            break
        case "check":
            g.beginPath(); g.moveTo(cx - s * 0.28, cy + s * 0.02); g.lineTo(cx - s * 0.08, cy + s * 0.22)
            g.lineTo(cx + s * 0.30, cy - s * 0.20); g.stroke()
            break
        case "alarm":
            g.beginPath(); g.arc(cx, cy + s * 0.04, s * 0.30, 0, Math.PI * 2); g.stroke()
            g.beginPath(); g.moveTo(cx, cy - s * 0.12); g.lineTo(cx, cy + s * 0.06); g.lineTo(cx + s * 0.12, cy + s * 0.14); g.stroke()
            break
        }
    }
}

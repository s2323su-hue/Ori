import QtQuick
import "."

// Today's garden: every tree grown in Focus today, planted across soft hills
// with grass, flowers and a couple of butterflies. Shown after a full set of
// rounds and from the Garden button.
Item {
    id: garden
    property var trees: []            // seeds, one per finished round
    property int minutes: 0
    signal closeRequested()

    readonly property bool night: Theme.red
    readonly property color skyTop: night ? "#160403" : Theme.dark ? "#101826" : "#dfeef3"
    readonly property color skyBottom: night ? "#2a0806" : Theme.dark ? "#1e3138" : "#f6f1e4"
    readonly property color hillBack: night ? "#4a0f0b" : Theme.dark ? "#2a4a3a" : "#b9d8a8"
    readonly property color hillFront: night ? "#6a160f" : Theme.dark ? "#355c45" : "#9fcb8c"

    // Where each tree stands: spread across the hills, back rows smaller.
    function spot(i, n) {
        var s = (trees[i] || i + 1) * 9301 + 49297
        function r() { s = (s * 16807) % 2147483647; return (s - 1) / 2147483646 }
        var cols = Math.max(1, n)
        var x = (i + 0.5) / cols + (r() - 0.5) * 0.6 / cols
        var row = n > 5 ? (i % 2) : 1                 // two rows once there are a few
        var depth = row === 0 ? 0.62 + r() * 0.1 : 0.86 + r() * 0.14
        return { x: Math.max(0.06, Math.min(0.94, x)), depth: depth, y: row === 0 ? 0.70 : 0.84 }
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: garden.skyTop }
            GradientStop { position: 1.0; color: garden.skyBottom }
        }
    }
    // sun (or moon) low in the sky
    Rectangle {
        x: parent.width * 0.78; y: parent.height * 0.12
        width: 110; height: 110; radius: 55
        color: garden.night ? "#ff6b5e" : Theme.dark ? "#f2efe6" : "#ffd98a"
        opacity: Theme.dark ? 0.85 : 0.95
        SequentialAnimation on scale {
            loops: Animation.Infinite; running: garden.visible
            NumberAnimation { to: 1.05; duration: 3000; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1.0; duration: 3000; easing.type: Easing.InOutSine }
        }
    }

    // hills, grass and flowers
    Canvas {
        id: land
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        Connections { target: Theme; function onDarkChanged() { land.requestPaint() } }
        onPaint: {
            var g = getContext("2d"), W = width, H = height
            g.reset()
            g.fillStyle = garden.hillBack
            g.beginPath(); g.moveTo(0, H * 0.70)
            g.bezierCurveTo(W * 0.25, H * 0.58, W * 0.55, H * 0.74, W, H * 0.62)
            g.lineTo(W, H); g.lineTo(0, H); g.closePath(); g.fill()
            g.fillStyle = garden.hillFront
            g.beginPath(); g.moveTo(0, H * 0.86)
            g.bezierCurveTo(W * 0.3, H * 0.76, W * 0.7, H * 0.92, W, H * 0.80)
            g.lineTo(W, H); g.lineTo(0, H); g.closePath(); g.fill()
            // grass tufts and flowers, the same every time
            var s = 1234
            function r() { s = (s * 16807) % 2147483647; return (s - 1) / 2147483646 }
            var flowerColors = garden.night ? ["#ff8a7a", "#ffb0a6"] : ["#f6a5b8", "#ffd27a", "#ffffff", "#b9a4ff"]
            for (var i = 0; i < 70; i++) {
                var x = r() * W, y = H * (0.80 + r() * 0.18)
                g.strokeStyle = garden.night ? "#8f241c" : Theme.dark ? "#4c7a5c" : "#6fa766"
                g.lineWidth = 2; g.lineCap = "round"
                g.beginPath()
                for (var k = -1; k <= 1; k++) { g.moveTo(x, y); g.quadraticCurveTo(x + k * 4, y - 8, x + k * 7, y - 14 - r() * 6) }
                g.stroke()
                if (r() < 0.45) {
                    g.fillStyle = flowerColors[Math.floor(r() * flowerColors.length)]
                    var fy = y - 16 - r() * 8
                    for (var p = 0; p < 5; p++) {
                        var a = p * Math.PI * 2 / 5
                        g.beginPath(); g.arc(x + Math.cos(a) * 4, fy + Math.sin(a) * 4, 3.4, 0, Math.PI * 2); g.fill()
                    }
                    g.fillStyle = "#f3c34a"
                    g.beginPath(); g.arc(x, fy, 2.4, 0, Math.PI * 2); g.fill()
                }
            }
        }
    }

    // the trees, popping up one after another
    Repeater {
        model: garden.trees.length
        TreeView {
            id: t
            required property int index
            readonly property var at: garden.spot(index, garden.trees.length)
            readonly property real size: Math.min(300, garden.height * 0.42) * at.depth
            width: size * 0.9; height: size
            x: garden.width * at.x - width / 2
            y: garden.height * at.y - height * 0.9
            z: Math.round(at.y * 100)
            seed: garden.trees[index]
            progress: 1
            showGround: false
            swaying: true
            opacity: at.depth < 0.8 ? 0.9 : 1
            scale: 0
            Component.onCompleted: pop.start()
            SequentialAnimation {
                id: pop
                PauseAnimation { duration: 250 + t.index * 160 }
                NumberAnimation { target: t; property: "scale"; to: 1; duration: 700; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
            }
        }
    }

    // butterflies
    Repeater {
        model: 2
        Item {
            id: fly
            required property int index
            width: 30; height: 24
            z: 200
            property real t: 0
            NumberAnimation on t { from: 0; to: Math.PI * 2; duration: 16000 + fly.index * 5000; loops: Animation.Infinite; running: garden.visible }
            x: garden.width * (0.3 + 0.35 * Math.sin(t + fly.index * 2))
            y: garden.height * (0.38 + 0.12 * Math.sin(t * 2.3 + fly.index))
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    width: 13; height: 18; radius: 7
                    x: index === 0 ? 2 : 15
                    color: fly.index === 0 ? (garden.night ? "#ff8a7a" : "#f6a5b8") : (garden.night ? "#ffb0a6" : "#ffd27a")
                    transformOrigin: index === 0 ? Item.Right : Item.Left
                    SequentialAnimation on rotation {
                        loops: Animation.Infinite; running: garden.visible
                        NumberAnimation { to: index === 0 ? -55 : 55; duration: 180 }
                        NumberAnimation { to: 0; duration: 180 }
                    }
                }
            }
            Rectangle { x: 13; y: 2; width: 4; height: 20; radius: 2; color: "#3a3a3a" }
        }
    }

    // caption
    Column {
        x: 64; y: 48
        spacing: 4
        z: 300
        Text {
            text: garden.trees.length === 0 ? "Your garden is waiting" : "Today's garden"
            font.family: Theme.uiFont; font.pixelSize: 52; font.weight: Font.Black
            color: garden.night ? "#ff6b5e" : Theme.dark ? "#f5f5f7" : "#2b3a2e"
        }
        Text {
            text: garden.trees.length === 0 ? "Finish a focus round to plant your first tree"
                  : garden.trees.length + (garden.trees.length === 1 ? " tree · " : " trees · ")
                    + (garden.minutes >= 60 ? Math.floor(garden.minutes / 60) + " h " + (garden.minutes % 60) + " min" : garden.minutes + " min")
                    + " of focus"
            font.family: Theme.serifFont; font.italic: true; font.pixelSize: 30
            color: garden.night ? "#ff8a7a" : Theme.dark ? "#cfe6d6" : "#4f7a5a"
        }
    }
    Pill {
        anchors.right: parent.right; anchors.rightMargin: 40; y: 40
        z: 300
        text: "Back to timer"; height: 58; fontSize: 19
        onClicked: garden.closeRequested()
    }
    MouseArea { anchors.fill: parent; z: -1 }   // keep taps from reaching the page underneath
}

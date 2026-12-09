import QtQuick
import "."
import QtQuick.Effects

// Liquid Glass card.
// - Over the wallpaper (Wallpaper.qml) it shows its own patch of the already-blurred
//   wallpaper (Theme.backdrop), so it's frosted without blurring anything itself.
// - `blurSource` still blurs a specific item behind it (album art on the music page).
// - A light-catching rim: bright along the top-left edge, faint along the bottom-right,
//   and a soft sheen across the top, like Apple's Liquid Glass.
Item {
    id: root
    property real radius: Theme.radius
    property color fill: Theme.glass
    property color edge: Theme.line
    property bool shadow: true
    property Item blurSource: null
    default property alias content: inner.data

    readonly property Item frostSource: blurSource ? blurSource : (Theme.wallOn ? Theme.backdrop : null)
    readonly property bool preblurred: blurSource === null

    Rectangle {
        id: shadowShape
        anchors.fill: parent
        radius: root.radius
        color: Theme.bg
        visible: false
    }
    MultiEffect {
        anchors.fill: shadowShape
        source: shadowShape
        visible: root.shadow
        shadowEnabled: true
        shadowColor: Theme.shadow
        shadowBlur: 1.0
        shadowVerticalOffset: 10
        opacity: 0.9
        maskEnabled: false
    }

    // Where this card sits over the frosted picture. Re-checked a few times a second while
    // shown, so cards that scroll or move keep the right patch.
    property int tick: 0
    Timer {
        interval: 250; repeat: true
        running: root.frostSource !== null && root.visible
        onTriggered: root.tick++
    }
    ShaderEffectSource {
        id: behind
        visible: false
        sourceItem: root.frostSource
        live: true
        sourceRect: (root.tick, root.width, root.height, root.frostSource)
                    ? root.mapToItem(root.frostSource, 0, 0, root.width, root.height) : Qt.rect(0, 0, 0, 0)
    }
    Rectangle { id: mask; anchors.fill: parent; radius: root.radius; visible: false; layer.enabled: true }
    MultiEffect {
        anchors.fill: parent
        visible: root.frostSource !== null
        source: behind
        blurEnabled: !root.preblurred
        blur: 1.0
        blurMax: 48
        saturation: root.preblurred ? 0.0 : 0.4
        maskEnabled: true
        maskSource: mask
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: root.fill
        border.width: Theme.wallOn ? 0 : 1
        border.color: root.edge
        Behavior on color { ColorAnimation { duration: Theme.normal } }
    }

    // Sheen: light falling on the top of the glass.
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        visible: Theme.wallOn && !Theme.red
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, Theme.dark ? 0.10 : 0.22) }
            GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, Theme.dark ? 0.06 : 0.02) }
        }
    }

    // Rim: bright top-left, fading round to a faint bottom-right.
    Canvas {
        id: rim
        anchors.fill: parent
        visible: Theme.wallOn && !Theme.red && width > 0 && height > 0
        property bool darkMode: Theme.dark
        onDarkModeChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            var g = getContext("2d")
            g.reset()
            var w = width, h = height, r = Math.min(root.radius, w / 2, h / 2), i = 0.75
            var grad = g.createLinearGradient(0, 0, w, h)
            grad.addColorStop(0.0, Qt.rgba(1, 1, 1, darkMode ? 0.55 : 0.95))
            grad.addColorStop(0.35, Qt.rgba(1, 1, 1, darkMode ? 0.12 : 0.35))
            grad.addColorStop(0.7, Qt.rgba(1, 1, 1, darkMode ? 0.05 : 0.15))
            grad.addColorStop(1.0, Qt.rgba(1, 1, 1, darkMode ? 0.22 : 0.55))
            g.strokeStyle = grad
            g.lineWidth = 1.5
            g.beginPath()
            g.moveTo(i + r, i)
            g.lineTo(w - i - r, i)
            g.arcTo(w - i, i, w - i, i + r, r)
            g.lineTo(w - i, h - i - r)
            g.arcTo(w - i, h - i, w - i - r, h - i, r)
            g.lineTo(i + r, h - i)
            g.arcTo(i, h - i, i, h - i - r, r)
            g.lineTo(i, i + r)
            g.arcTo(i, i, i + r, i, r)
            g.closePath()
            g.stroke()
        }
    }

    Item { id: inner; anchors.fill: parent }
}

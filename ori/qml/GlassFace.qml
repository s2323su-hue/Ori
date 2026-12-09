import QtQuick
import QtQuick.Effects
import "."

// One glass clock digit (the "glass" palette). The digit's shape cuts a window into the
// frosted wallpaper (Theme.backdrop), with a bright bevel on the top-left edge, a soft
// darker edge bottom-right and a milky tint, so it reads like a thick piece of glass.
// Loaded by name from ClockPage's Digit, so if this fails the digit just keeps its colour.
Item {
    id: face
    property Item shape: null        // the digit's shape (its layer), set by ClockPage
    anchors.fill: parent

    // Light on the top-left edge.
    MultiEffect {
        x: -2.5; y: -3; width: face.width; height: face.height
        source: face.shape
        brightness: 1.0
        colorization: 1.0
        colorizationColor: "#ffffff"
        opacity: Theme.dark ? 0.45 : 0.75
    }
    // Soft shadow edge bottom-right, and a little depth under the glass.
    MultiEffect {
        x: 3; y: 5; width: face.width; height: face.height
        source: face.shape
        colorization: 1.0
        colorizationColor: "#000000"
        brightness: -1.0
        blurEnabled: true
        blur: 0.35
        blurMax: 24
        opacity: Theme.dark ? 0.35 : 0.18
    }

    // The glass body: this digit's patch of frosted wallpaper, cut to the digit's shape.
    property int tick: 0
    Timer { interval: 120; repeat: true; running: face.visible && Theme.backdrop !== null; onTriggered: face.tick++ }
    ShaderEffectSource {
        id: patch
        visible: false
        live: true
        sourceItem: Theme.backdrop
        sourceRect: (face.tick, face.width, face.height, Theme.backdrop)
                    ? face.mapToItem(Theme.backdrop, 0, 0, face.width, face.height) : Qt.rect(0, 0, 0, 0)
    }
    MultiEffect {
        anchors.fill: parent
        source: patch
        brightness: Theme.dark ? 0.22 : 0.16
        saturation: 0.35
        maskEnabled: true
        maskSource: face.shape
    }
    // Milky tint, so the digits stay readable over busy pictures.
    Rectangle { id: milk; anchors.fill: parent; visible: false; color: Qt.rgba(1, 1, 1, Theme.dark ? 0.10 : 0.22) }
    MultiEffect {
        anchors.fill: parent
        source: milk
        maskEnabled: true
        maskSource: face.shape
    }
}

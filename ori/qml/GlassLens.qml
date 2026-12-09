import QtQuick
import QtQuick.Effects
import "."

// One Liquid Glass clock digit: a thick, rounded slab of glass that bends the wallpaper
// behind it, with light caught inside its edges (shaders/glass.frag). Used as the digit's
// layer effect from ClockPage. If the shader isn't available, it falls back to GlassFace.qml.
Item {
    id: lens
    property Item shape: null        // the digit's shape (its layer), set by ClockPage
    anchors.fill: parent
    readonly property real margin: 48                   // extra picture around the digit for the bent edges
    readonly property bool shaderOk: fx.status !== ShaderEffect.Error && Theme.lensBackdrop !== null

    // A soft shadow under the glass, so it sits above the wallpaper.
    MultiEffect {
        x: 0; y: 8; width: lens.width; height: lens.height
        visible: lens.shaderOk
        source: lens.shape
        autoPaddingEnabled: false
        colorization: 1.0
        colorizationColor: "#000000"
        brightness: -1.0
        blurEnabled: true
        blur: 1.0
        blurMax: 32
        opacity: Theme.dark ? 0.30 : 0.14
    }

    // The height map: the digit blurred, so each stroke is a soft dome (flat on top,
    // curving down at the edges). Its slope is the glass's surface.
    MultiEffect {
        id: dome
        anchors.fill: parent
        visible: false
        source: lens.shape
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1.0
        blurMax: 32
    }
    ShaderEffectSource { id: domeTex; sourceItem: dome; hideSource: true; visible: false; live: true }

    // The wallpaper as seen behind this digit (a little larger, for the bent edges).
    // Re-aimed a few times a second, because the digits float.
    property int tick: 0
    Timer { interval: 100; repeat: true; running: lens.visible && Theme.lensBackdrop !== null; onTriggered: lens.tick++ }
    ShaderEffectSource {
        id: patch
        visible: false
        live: true
        sourceItem: Theme.lensBackdrop
        sourceRect: (lens.tick, lens.width, lens.height, Theme.lensBackdrop)
                    ? lens.mapToItem(Theme.lensBackdrop, -lens.margin, -lens.margin,
                                     lens.width + 2 * lens.margin, lens.height + 2 * lens.margin)
                    : Qt.rect(0, 0, 0, 0)
    }

    ShaderEffect {
        id: fx
        anchors.fill: parent
        visible: lens.shaderOk
        property var shape: lens.shape
        property var heightMap: domeTex
        property var backdrop: patch
        property vector2d texel: Qt.vector2d(1 / Math.max(1, width), 1 / Math.max(1, height))
        property vector2d bgOrigin: Qt.vector2d(lens.margin / (width + 2 * lens.margin), lens.margin / (height + 2 * lens.margin))
        property vector2d bgSize: Qt.vector2d(width / (width + 2 * lens.margin), height / (height + 2 * lens.margin))
        property real refraction: 30
        property real darkMode: Theme.dark ? 1 : 0
        property real tintMix: 0.12
        fragmentShader: "shaders/glass.frag.qsb"
        onStatusChanged: if (status === ShaderEffect.Error) console.warn("glass digits: shader unavailable, using the simple glass. " + log)
    }

    // Fallback: the older frosted look.
    Loader {
        anchors.fill: parent
        active: !lens.shaderOk
        source: "GlassFace.qml"
        onLoaded: item.shape = Qt.binding(function() { return lens.shape })
    }
}

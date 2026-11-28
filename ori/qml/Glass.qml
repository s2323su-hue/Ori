import QtQuick
import "."
import QtQuick.Effects

// Frosted card. On flat light/dark backgrounds the frost is mostly the
// translucent fill, hairline edge and soft shadow; `blurSource` adds real blur
// of whatever sits behind it (used over album art).
Item {
    id: root
    property real radius: Theme.radius
    property color fill: Theme.glass
    property color edge: Theme.line
    property bool shadow: true
    property Item blurSource: null
    default property alias content: inner.data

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

    ShaderEffectSource {
        id: behind
        visible: false
        sourceItem: root.blurSource
        live: true
        sourceRect: root.blurSource ? root.mapToItem(root.blurSource, 0, 0, root.width, root.height) : Qt.rect(0, 0, 0, 0)
    }
    Rectangle { id: mask; anchors.fill: parent; radius: root.radius; visible: false; layer.enabled: true }
    MultiEffect {
        anchors.fill: parent
        visible: root.blurSource !== null
        source: behind
        blurEnabled: true
        blur: 1.0
        blurMax: 48
        saturation: 0.4
        maskEnabled: true
        maskSource: mask
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: root.fill
        border.width: 1
        border.color: root.edge
        Behavior on color { ColorAnimation { duration: Theme.normal } }
    }
    Item { id: inner; anchors.fill: parent }
}

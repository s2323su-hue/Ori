import QtQuick
import "."

// Style "collage": chunky 3D letters. Each line flips in at one of four tidy spots
// (alternating left and right), extruded like a sticker block and turned slightly
// in perspective. Older lines sink back into the distance; at most four on screen.
Item {
    id: collage
    property var page: null
    readonly property int index: page ? page.index : -1
    property var pieces: []
    property int slot: 0
    readonly property int maxPieces: 4
    // Four spots, as fractions of the screen; the layout zig-zags so it never piles up.
    readonly property var slots: [
        { x: 0.07, y: 0.08, side: -1 },
        { x: 0.50, y: 0.30, side: 1 },
        { x: 0.10, y: 0.52, side: -1 },
        { x: 0.46, y: 0.70, side: 1 }
    ]

    function reset() {
        for (var i = 0; i < pieces.length; i++) pieces[i].leave()
        pieces = []
        slot = 0
    }
    onIndexChanged: {
        if (!page || index < 0) return
        var text = page.lines[index] ? page.lines[index].text : ""
        if (!text.length) return
        var keep = []
        for (var i = 0; i < pieces.length; i++) {
            var age = pieces.length - i
            if (age >= maxPieces) pieces[i].leave()
            else { pieces[i].age = age; keep.push(pieces[i]) }
        }
        var s = slots[slot % slots.length]
        slot++
        keep.push(pieceComponent.createObject(collage, {
            text: text, spot: s, colorIdx: index % 5, chaos: page.chaos
        }))
        pieces = keep
    }

    Component {
        id: pieceComponent
        Item {
            id: piece
            property string text: ""
            property var spot: ({ x: 0.1, y: 0.1, side: -1 })
            property int colorIdx: 0
            property real chaos: 1
            property int age: 0

            readonly property real jx: (Math.random() - 0.5) * 40
            readonly property real jy: (Math.random() - 0.5) * 30
            readonly property real tilt: (Math.random() * 5 - 2.5) * chaos
            readonly property real fontSize: {
                var n = text.length
                return n <= 14 ? 92 : n <= 26 ? 76 : n <= 40 ? 62 : 52
            }
            readonly property color face: Theme.lyricAccents[colorIdx % Theme.lyricAccents.length]
            readonly property int depth: Math.round(fontSize * 0.13)

            width: front.width + depth
            height: front.height + depth
            x: Math.max(24, Math.min(collage.width - width - 24, spot.x * collage.width + jx))
            y: Math.max(16, Math.min(collage.height - height - 16, spot.y * collage.height + jy))
            z: 100 - age
            rotation: tilt

            // 3D: a little perspective turn toward the middle of the screen.
            transform: [
                Rotation {
                    id: turnY
                    axis { x: 0; y: 1; z: 0 }
                    angle: -piece.spot.side * 14 * piece.chaos
                    origin.x: piece.width / 2; origin.y: piece.height / 2
                },
                Rotation {
                    id: flipX
                    axis { x: 1; y: 0; z: 0 }
                    angle: 8
                    origin.x: piece.width / 2; origin.y: piece.height
                }
            ]

            // The extruded block: copies stepping down-right, darker toward the back,
            // flattened into one layer so it stays cheap to draw.
            Item {
                id: block
                anchors.fill: parent
                layer.enabled: true
                layer.smooth: true
                Repeater {
                    model: piece.depth
                    Text {
                        required property int index
                        x: piece.depth - index; y: piece.depth - index
                        width: front.width
                        text: piece.text
                        wrapMode: Text.WordWrap
                        font: front.font
                        lineHeight: 0.92
                        color: Qt.darker(piece.face, 1.25 + (piece.depth - index) / piece.depth * 0.9)
                    }
                }
                Text {
                    id: front
                    x: 0; y: 0
                    width: Math.min(implicitWidth, collage.width * 0.5)
                    text: piece.text
                    wrapMode: Text.WordWrap
                    font.family: Theme.uiFont
                    font.pixelSize: piece.fontSize
                    font.weight: Font.Black
                    font.letterSpacing: -piece.fontSize * 0.03
                    lineHeight: 0.92
                    color: piece.face
                }
            }

            // Ageing: older lines sink back.
            opacity: 0
            scale: 0.8
            readonly property real restOpacity: age === 0 ? 1 : Math.max(0.15, 0.6 - age * 0.15)
            readonly property real restScale: age === 0 ? 1 : Math.max(0.72, 0.92 - age * 0.06)
            onAgeChanged: settle.restart()
            Component.onCompleted: enter.start()

            ParallelAnimation {
                id: enter
                NumberAnimation { target: piece; property: "opacity"; to: 1; duration: 300 }
                NumberAnimation { target: piece; property: "scale"; to: 1; duration: 700; easing.type: Easing.OutBack; easing.overshoot: 1.6 }
                NumberAnimation { target: flipX; property: "angle"; from: -80; to: 8; duration: 750; easing.type: Easing.OutBack; easing.overshoot: 1.3 }
            }
            ParallelAnimation {
                id: settle
                NumberAnimation { target: piece; property: "opacity"; to: piece.restOpacity; duration: 700 }
                NumberAnimation { target: piece; property: "scale"; to: piece.restScale; duration: 700; easing.type: Easing.OutCubic }
                NumberAnimation { target: flipX; property: "angle"; to: 8 + piece.age * 6; duration: 700; easing.type: Easing.OutCubic }
            }
            function leave() { enter.stop(); settle.stop(); out.start() }
            SequentialAnimation {
                id: out
                ParallelAnimation {
                    NumberAnimation { target: piece; property: "opacity"; to: 0; duration: 550 }
                    NumberAnimation { target: piece; property: "scale"; to: 0.6; duration: 550; easing.type: Easing.InCubic }
                    NumberAnimation { target: flipX; property: "angle"; to: 60; duration: 550; easing.type: Easing.InCubic }
                }
                ScriptAction { script: piece.destroy() }
            }
        }
    }
}

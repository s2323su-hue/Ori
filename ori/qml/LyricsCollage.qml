import QtQuick
import "."

// Style "collage": each line lands somewhere new, in its own size, tilt and type,
// and the song builds up like a poster. Older lines fade back and drift away.
Item {
    id: collage
    property var page: null
    readonly property int index: page ? page.index : -1
    property var pieces: []
    property var recentCells: []
    readonly property int maxPieces: 6

    function reset() {
        for (var i = 0; i < pieces.length; i++) pieces[i].leave()
        pieces = []
        recentCells = []
    }
    onIndexChanged: {
        if (!page || index < 0) return
        var text = page.lines[index] ? page.lines[index].text : ""
        if (!text.length) return
        // Older pieces step back.
        var keep = []
        for (var i = 0; i < pieces.length; i++) {
            var age = pieces.length - i
            if (age >= maxPieces) pieces[i].leave()
            else { pieces[i].age = age; keep.push(pieces[i]) }
        }
        // Pick one of nine cells not used recently.
        var cell, tries = 0
        do { cell = Math.floor(Math.random() * 9); tries++ } while (recentCells.indexOf(cell) >= 0 && tries < 20)
        recentCells = recentCells.concat([cell]).slice(-4)
        var p = pieceComponent.createObject(collage, { text: text, cell: cell, chaos: page.chaos })
        keep.push(p)
        pieces = keep
    }

    Component {
        id: pieceComponent
        Text {
            id: piece
            property int cell: 4
            property int age: 0
            property real chaos: 1
            // Dice rolled once when the piece is made (these have no dependencies).
            readonly property real r1: Math.random()
            readonly property real r2: Math.random()
            readonly property real r3: Math.random()
            readonly property real r4: Math.random()
            readonly property int accentIdx: Math.floor(Math.random() * 5)
            readonly property bool useAccent: Math.random() < 0.35
            readonly property bool serif: Math.random() < 0.3
            readonly property real tilt: (Math.random() * 16 - 8)
            readonly property real size: {
                var n = text.length
                var base = n <= 14 ? 96 : n <= 26 ? 76 : n <= 40 ? 60 : 48
                return base * (0.85 + r3 * 0.35)
            }
            width: Math.min(implicitWidth, collage.width * 0.55)
            wrapMode: Text.WordWrap
            font.family: serif ? Theme.serifFont : Theme.uiFont
            font.italic: serif
            font.weight: serif ? Font.Normal : Font.Black
            font.pixelSize: size
            font.letterSpacing: serif ? 0 : -1.5
            lineHeight: 0.92
            color: age === 0 ? (useAccent ? Theme.lyricAccents[accentIdx % Theme.lyricAccents.length] : Theme.ink) : Theme.muted
            Behavior on color { ColorAnimation { duration: 800 } }

            // Place in the chosen cell with some jitter, kept on screen.
            x: Math.max(30, Math.min(collage.width - width - 30, (cell % 3) * collage.width / 3 + (r1 - 0.3) * collage.width / 6))
            y: Math.max(20, Math.min(collage.height - height - 20, Math.floor(cell / 3) * collage.height / 3 + (r2 - 0.3) * collage.height / 8))
            rotation: tilt * chaos
            z: 100 - age

            opacity: 0
            scale: 0.6
            readonly property real restOpacity: age === 0 ? 1 : Math.max(0.12, 0.55 - age * 0.09)
            readonly property real restScale: age === 0 ? 1 : Math.max(0.7, 0.94 - age * 0.04)
            onAgeChanged: { settle.restart() }
            Component.onCompleted: enter.start()

            ParallelAnimation {
                id: enter
                NumberAnimation { target: piece; property: "opacity"; to: 1; duration: 350 }
                NumberAnimation { target: piece; property: "scale"; to: 1; duration: 650; easing.type: Easing.OutBack; easing.overshoot: 2.0 }
                NumberAnimation { target: piece; property: "rotation"; from: piece.tilt * piece.chaos + (piece.r4 < 0.5 ? -14 : 14); to: piece.tilt * piece.chaos; duration: 650; easing.type: Easing.OutBack }
            }
            ParallelAnimation {
                id: settle
                NumberAnimation { target: piece; property: "opacity"; to: piece.restOpacity; duration: 700 }
                NumberAnimation { target: piece; property: "scale"; to: piece.restScale; duration: 700; easing.type: Easing.OutCubic }
            }
            function leave() { settle.stop(); enter.stop(); out.start() }
            SequentialAnimation {
                id: out
                ParallelAnimation {
                    NumberAnimation { target: piece; property: "opacity"; to: 0; duration: 600 }
                    NumberAnimation { target: piece; property: "y"; to: piece.y - 60; duration: 600; easing.type: Easing.InCubic }
                }
                ScriptAction { script: piece.destroy() }
            }
        }
    }
}

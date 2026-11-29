import QtQuick
import QtQuick.Effects
import "."

// Style "collage": a poster, like the Morning Blues speaker.
// Huge flat capital letters run along the top and bottom of the screen, one lyric at a time,
// alternating between the two. The album cover sits in the middle in front of the words, so the
// letters tuck behind it and the poster has depth without any 3D tricks. A new line rises out from
// behind the cover; the previous line stays in the other band, dimmed; older lines are gone.
Item {
    id: collage
    property var page: null
    readonly property int index: page ? page.index : -1
    readonly property var np: page ? page.np : ({})
    property var pieces: []
    property int count: 0

    // Layout, as fractions of the screen height.
    readonly property real band: 0.31          // height of each band of text
    readonly property real edge: 0.03          // gap between the text and the screen edge
    readonly property real cover: 0.50         // album cover size
    readonly property color paper: Theme.red ? "#1a0505" : "#0d0d10"
    readonly property color ink: Theme.red ? Theme.ink : "#ffffff"

    function reset() {
        for (var i = 0; i < pieces.length; i++) pieces[i].leave()
        pieces = []
        count = 0
    }

    onIndexChanged: {
        if (!page || index < 0) return
        var text = page.lines[index] ? page.lines[index].text : ""
        if (!text.length) return
        var band = count % 2          // 0 = top, 1 = bottom
        count++
        var keep = []
        for (var i = 0; i < pieces.length; i++) {
            var p = pieces[i]
            if (p.band === band) p.leave()                 // the old line in this band makes room
            else { p.age = 1; keep.push(p) }               // the other one dims but stays
        }
        keep.push(pieceComponent.createObject(words, { text: text.toUpperCase(), band: band }))
        pieces = keep
    }

    // ---------- backdrop: the cover, blurred and darkened ----------
    Rectangle { anchors.fill: parent; color: collage.paper }
    Image {
        id: wash
        anchors.fill: parent
        source: np.artwork || ""
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(200, 200)
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: wash
        visible: wash.status === Image.Ready && !Theme.red
        blurEnabled: true; blur: 1.0; blurMax: 64
        saturation: 0.6
        brightness: -0.35
        opacity: 0.9
    }

    // ---------- the words, behind the cover ----------
    Item {
        id: words
        x: 0; width: parent.width; height: parent.height
        z: 1
        // Slow drift against the cover: a little parallax so the layers feel apart.
        SequentialAnimation on y {
            loops: Animation.Infinite
            NumberAnimation { from: 5; to: -5; duration: 5200; easing.type: Easing.InOutSine }
            NumberAnimation { from: -5; to: 5; duration: 5200; easing.type: Easing.InOutSine }
        }
    }

    // ---------- the cover, in front ----------
    Item {
        id: coverBox
        z: 2
        width: collage.height * collage.cover; height: width
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        SequentialAnimation on anchors.verticalCenterOffset {
            loops: Animation.Infinite
            NumberAnimation { from: -5; to: 5; duration: 5200; easing.type: Easing.InOutSine }
            NumberAnimation { from: 5; to: -5; duration: 5200; easing.type: Easing.InOutSine }
        }
        Rectangle { id: shadowShape; anchors.fill: parent; radius: 26; color: "#000"; visible: false }
        MultiEffect {
            anchors.fill: parent; source: shadowShape
            shadowEnabled: true; shadowBlur: 1.0; shadowVerticalOffset: 22; shadowColor: Qt.rgba(0, 0, 0, 0.7)
        }
        Image {
            id: art
            anchors.fill: parent
            source: np.artwork || ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(640, 640)
            asynchronous: true
            visible: false
        }
        Rectangle { id: artMask; anchors.fill: parent; radius: 26; visible: false; layer.enabled: true }
        MultiEffect {
            anchors.fill: parent; source: art
            maskEnabled: true; maskSource: artMask
            opacity: art.status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 400 } }
        }
        // No artwork: a plain glass tile.
        Rectangle {
            anchors.fill: parent; radius: 26
            visible: art.status !== Image.Ready
            color: Qt.rgba(1, 1, 1, 0.08); border.color: Qt.rgba(1, 1, 1, 0.16)
        }
    }

    Component {
        id: pieceComponent
        Text {
            id: piece
            property int band: 0            // 0 = top, 1 = bottom
            property int age: 0             // 0 = current line, 1 = previous line
            readonly property real boxH: collage.height * collage.band
            readonly property real homeY: band === 0 ? collage.height * collage.edge
                                                     : collage.height * (1 - collage.edge) - boxH
            // Where the line starts: tucked behind the cover, then it rises out.
            readonly property real hiddenY: band === 0 ? homeY + collage.height * 0.10
                                                       : homeY - collage.height * 0.10

            x: collage.width * 0.04
            width: collage.width * 0.92
            height: boxH
            y: hiddenY
            opacity: 0
            wrapMode: Text.WordWrap
            fontSizeMode: Text.Fit
            minimumPixelSize: 34
            font.family: Theme.uiFont
            font.pixelSize: 230
            font.weight: Font.Black
            font.letterSpacing: -3
            lineHeight: 0.86
            horizontalAlignment: Text.AlignLeft
            // Top words sit low in their band and bottom words high, so both tuck behind the cover.
            verticalAlignment: band === 0 ? Text.AlignBottom : Text.AlignTop
            color: collage.ink

            onAgeChanged: settle.restart()
            Component.onCompleted: enter.start()

            ParallelAnimation {
                id: enter
                NumberAnimation { target: piece; property: "y"; to: piece.homeY; duration: 650; easing.type: Easing.OutCubic }
                NumberAnimation { target: piece; property: "opacity"; to: 1; duration: 420 }
            }
            ParallelAnimation {
                id: settle
                NumberAnimation { target: piece; property: "opacity"; to: piece.age === 0 ? 1 : 0.28; duration: 600 }
            }
            function leave() { enter.stop(); settle.stop(); out.start() }
            SequentialAnimation {
                id: out
                ParallelAnimation {
                    NumberAnimation { target: piece; property: "y"; to: piece.band === 0 ? piece.homeY - collage.height * 0.12
                                                                                        : piece.homeY + collage.height * 0.12
                                      duration: 450; easing.type: Easing.InCubic }
                    NumberAnimation { target: piece; property: "opacity"; to: 0; duration: 450 }
                }
                ScriptAction { script: piece.destroy() }
            }
        }
    }
}

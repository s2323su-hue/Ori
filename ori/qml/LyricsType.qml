import QtQuick
import "."

// Style "type": the line is typed out letter by letter with a blinking caret;
// the previous line slides up, small and quiet.
Item {
    id: typer
    property var page: null
    readonly property int index: page ? page.index : -1
    property string full: ""
    property string previous: ""
    property int shown: 0

    function reset() { full = ""; previous = ""; shown = 0; typing.stop() }
    onIndexChanged: {
        if (!page) return
        var text = index >= 0 && page.lines[index] ? page.lines[index].text : ""
        if (full) previous = full
        full = text
        shown = 0
        prevAnim.restart()
        typing.stop()
        if (text.length) {
            // Type in about the first 45% of the line, but never slower than 70 ms a letter.
            typing.interval = Math.max(18, Math.min(70, page.lineMs * 0.45 / text.length))
            typing.start()
        }
    }
    readonly property real fontSize: full.length <= 18 ? 120 : full.length <= 32 ? 96 : full.length <= 50 ? 78 : 62

    Timer {
        id: typing
        repeat: true
        onTriggered: { if (typer.shown < typer.full.length) typer.shown++; else stop() }
    }

    Text {
        id: prev
        x: 100; width: parent.width - 200
        y: main.y - implicitHeight - 36
        text: typer.previous
        wrapMode: Text.WordWrap
        font.family: Theme.uiFont; font.pixelSize: 34; font.weight: Font.Bold
        color: Theme.muted
        opacity: 0.6
        ParallelAnimation {
            id: prevAnim
            NumberAnimation { target: prev; property: "opacity"; from: 0; to: 0.6; duration: 500 }
            NumberAnimation { target: prevShift; property: "y"; from: 60; to: 0; duration: 500; easing.type: Easing.OutCubic }
        }
        transform: Translate { id: prevShift }
    }

    Text {
        id: main
        x: 100; width: parent.width - 200
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: 30
        // Untyped letters are kept but transparent, so the line never reflows while typing.
        textFormat: Text.StyledText
        text: {
            var esc = function(t) { return t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
            return esc(typer.full.substring(0, typer.shown)) + "<font color='#00000000'>" + esc(typer.full.substring(typer.shown)) + "</font>"
        }
        wrapMode: Text.WordWrap
        font.family: Theme.uiFont; font.pixelSize: typer.fontSize; font.weight: Font.Black; font.letterSpacing: -2
        lineHeight: 0.95
        color: Theme.ink
    }

    // Caret, sitting after the last typed letter (approximated on the last line).
    Rectangle {
        id: caret
        width: typer.fontSize * 0.09; height: typer.fontSize * 0.85; radius: width / 2
        color: Theme.lyricAccents[1]
        visible: typer.full.length > 0
        x: main.x + Math.min(main.width, metrics.advanceWidth(lastLineTyped())) + 8
        y: main.y + main.height - height - typer.fontSize * 0.12
        function lastLineTyped() {
            // Good enough for one or two lines: measure the typed text after the last wrap.
            var typed = typer.full.substring(0, typer.shown)
            var words = typed.split(" "), line = "", out = ""
            for (var i = 0; i < words.length; i++) {
                var test = line ? line + " " + words[i] : words[i]
                if (metrics.advanceWidth(test) > main.width && line) { line = words[i] } else line = test
            }
            return line
        }
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            NumberAnimation { to: 0; duration: 450 }
            NumberAnimation { to: 1; duration: 450 }
        }
    }
    FontMetrics { id: metrics; font: main.font }
}

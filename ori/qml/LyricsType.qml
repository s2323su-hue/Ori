import QtQuick
import "."

// Style "type": one line at a time, typed out letter by letter in a plain,
// clean typeface (Arimo, a Helvetica/Arial-style sans), left-aligned in a
// narrow column in the middle of the screen.
Item {
    id: typer
    property var page: null
    readonly property int index: page ? page.index : -1
    property string full: ""
    property int shown: 0

    function reset() { full = ""; shown = 0; typing.stop() }
    onIndexChanged: {
        if (!page) return
        var text = index >= 0 && page.lines[index] ? page.lines[index].text : ""
        typing.stop()
        if (!text.length) {           // instrumental gap: fade the line away
            clearAnim.restart()
            return
        }
        clearAnim.stop()
        block.opacity = 1
        full = text
        shown = 0
        // Type in about the first 45% of the line, between 25 and 75 ms a letter.
        typing.interval = Math.max(25, Math.min(75, page.lineMs * 0.45 / text.length))
        typing.start()
    }
    // Bigger for short lines, but always inside the column.
    readonly property real fontSize: full.length <= 20 ? 84 : full.length <= 40 ? 72 : full.length <= 70 ? 60 : 50

    Timer {
        id: typing
        repeat: true
        onTriggered: { if (typer.shown < typer.full.length) typer.shown++; else stop() }
    }
    SequentialAnimation {
        id: clearAnim
        NumberAnimation { target: block; property: "opacity"; to: 0; duration: 500 }
        ScriptAction { script: { typer.full = ""; typer.shown = 0 } }
    }

    Item {
        id: block
        width: Math.min(620, typer.width - 200)
        height: words.height
        anchors.centerIn: parent

        Text {
            id: words
            width: parent.width
            // Untyped letters are there but invisible, so the line never reflows while typing.
            textFormat: Text.StyledText
            text: {
                var esc = function(t) { return t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
                return esc(typer.full.substring(0, typer.shown)) + "<font color='#00000000'>" + esc(typer.full.substring(typer.shown)) + "</font>"
            }
            wrapMode: Text.WordWrap
            font.family: Theme.typeFont
            font.pixelSize: typer.fontSize
            font.weight: Font.Normal
            lineHeight: 1.05
            color: Theme.ink
        }

        // Thin blinking caret after the last typed letter.
        Rectangle {
            id: caret
            width: Math.max(3, typer.fontSize * 0.045); height: typer.fontSize * 0.9
            color: Theme.ink
            visible: typer.full.length > 0
            readonly property var pos: caretPos(typer.shown, typer.full, words.width)
            x: pos.x + 4
            y: pos.y + typer.fontSize * 0.12
            function caretPos(n, full, maxW) {
                // Re-wrap the text the same way the Text does, to find where the typing has got to.
                var typedLen = n, parts = full.split(" "), line = "", row = 0, used = 0
                for (var i = 0; i < parts.length && used < typedLen; i++) {
                    var test = line ? line + " " + parts[i] : parts[i]
                    if (line && metrics.advanceWidth(test) > maxW) { row++; line = parts[i] } else line = test
                    used += parts[i].length + (i > 0 ? 1 : 0)
                }
                var over = used - typedLen          // letters of the current word not typed yet
                var done = over > 0 ? line.substring(0, line.length - over) : line
                return { x: metrics.advanceWidth(done), y: row * metrics.height * 1.05 }
            }
            SequentialAnimation on opacity {
                loops: Animation.Infinite
                NumberAnimation { to: 0; duration: 450 }
                NumberAnimation { to: 1; duration: 450 }
            }
        }
    }
    FontMetrics { id: metrics; font: words.font }
}

import QtQuick
import "."

// Style "playful": one line at a time; every line rolls its own entrance, drift and exit.
Item {
    id: playful
    property var page: null
    property var current: null
    readonly property int index: page ? page.index : -1

    function reset() {
        if (current) current.leave()
        current = null
    }
    onIndexChanged: {
        if (!page) return
        if (current) current.leave()
        current = null
        var text = index >= 0 && page.lines[index] ? page.lines[index].text : ""
        if (text.length)
            current = lineComponent.createObject(stage, { text: text, chaos: page.chaos, lineSeconds: page.lineSeconds })
    }

    Component { id: lineComponent; LyricLine {} }
    Item { id: stage; anchors.fill: parent }
}

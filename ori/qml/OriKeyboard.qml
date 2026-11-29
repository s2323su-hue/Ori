import QtQuick
import "."

// Ori's own on-screen keyboard. Each key sends a real key press to whatever has
// focus (the text box on the web page), so it works on any site.
Item {
    id: kb
    property bool shown: false
    property bool shift: false
    property bool caps: false
    property bool symbols: false
    height: 330
    signal hideRequested()
    signal accepted()
    // When set (e.g. Ori's own search box), keys edit this item's text directly;
    // otherwise they're sent as key presses to whatever has focus (web pages).
    property Item target: null

    readonly property var letters: [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p", "⌫"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l", "↵"],
        ["⇧", "z", "x", "c", "v", "b", "n", "m", "@", ".", "⇧"],
        ["123", "-", "_", " ", ".com", "▾"]
    ]
    readonly property var syms: [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "⌫"],
        ["!", "#", "$", "%", "&", "*", "(", ")", "'", "↵"],
        ["+", "=", "/", ":", ";", "?", ",", "\"", "@", ".", "~"],
        ["ABC", "-", "_", " ", ".com", "▾"]
    ]
    readonly property var rows: symbols ? syms : letters

    function press(k) {
        if (target) {
            if (k === "⌫") { target.text = target.text.slice(0, -1); return }
            if (k === "↵") { kb.accepted(); return }
        }
        if (k === "⌫") ori.press_key("Backspace")
        else if (k === "↵") ori.press_key("Enter")
        else if (k === "⇧") { if (shift) caps = !caps; shift = !shift || caps }
        else if (k === "123" || k === "ABC") symbols = !symbols
        else if (k === "▾") kb.hideRequested()
        else {
            var ch = shift && k.length === 1 ? k.toUpperCase() : k
            if (target) target.text += ch
            else ori.type_text(ch)
            if (shift && !caps) shift = false
        }
    }
    function width_(k) {
        return k === " " ? 5 : (k === "↵" || k === ".com") ? 1.8 : (k === "123" || k === "ABC" || k === "⌫") ? 1.4 : 1
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.dark ? "#1b1b20" : "#d9d8dd"
        Rectangle { width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.12) }
    }

    Column {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8
        Repeater {
            model: kb.rows
            delegate: Row {
                id: krow
                required property var modelData
                readonly property real units: {
                    var u = 0
                    for (var i = 0; i < modelData.length; i++) u += kb.width_(modelData[i])
                    return u
                }
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                Repeater {
                    model: krow.modelData
                    delegate: Item {
                        id: key
                        required property string modelData
                        readonly property bool special: ["⌫", "↵", "⇧", "123", "ABC", "▾", ".com"].indexOf(modelData) >= 0
                        width: (kb.width - 20 - 8 * (krow.modelData.length - 1)) * kb.width_(modelData) / krow.units
                        height: (kb.height - 20 - 24) / 4
                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: area.pressed ? (Theme.dark ? "#55555f" : "#ffffff")
                                 : key.modelData === "⇧" && kb.shift ? (Theme.dark ? "#f5f5f7" : "#17161c")
                                 : key.special ? (Theme.dark ? "#2e2e36" : "#b9b8c0")
                                 : (Theme.dark ? "#3a3a43" : "#ffffff")
                            border.width: kb.caps && key.modelData === "⇧" ? 2 : 0
                            border.color: Theme.accent
                        }
                        Text {
                            anchors.centerIn: parent
                            text: key.modelData === " " ? "space"
                                : (kb.shift && key.modelData.length === 1 ? key.modelData.toUpperCase() : key.modelData)
                            font.family: Theme.uiFont
                            font.pixelSize: key.modelData.length === 1 ? 28 : 20
                            font.weight: Font.DemiBold
                            color: key.modelData === "⇧" && kb.shift ? (Theme.dark ? "#17161c" : "#ffffff") : Theme.ink
                        }
                        // Keys never take focus, so the web page's text box keeps it.
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            onPressed: kb.press(key.modelData)
                            onPressAndHold: if (key.modelData === "⌫") repeat.start()
                            onReleased: repeat.stop()
                            onCanceled: repeat.stop()
                        }
                        Timer { id: repeat; interval: 70; repeat: true; onTriggered: kb.press("⌫") }
                    }
                }
            }
        }
    }
}

import QtQuick
import "."

// MorningBlues-style lyrics: one line at a time, each with its own personality.
Item {
    id: page
    property bool active: false
    readonly property var np: ori.nowPlaying
    readonly property var lines: ori.lyrics
    property int index: -2
    property var current: null
    property real chaos: ori.lyricsTuning.chaos !== undefined ? ori.lyricsTuning.chaos : 1.0
    property real lineSeconds: ori.lyricsTuning.line_seconds || 3.2
    readonly property bool synced: ori.lyricsStatus === "ok"
    readonly property bool gap: synced && index >= 0 && lines[index] && lines[index].text === ""

    // knob 2: turn = calmer / wilder
    function knob(kind, dir) {
        if (kind === "turn") {
            chaos = Math.max(0, Math.min(1.5, chaos + dir * 0.1))
            ori.run("ui.toast", { text: chaos < 0.3 ? "Calm" : chaos < 0.9 ? "Playful" : chaos < 1.25 ? "Very playful" : "Wild" })
        } else if (kind === "press") {
            index = -2   // replay current line with fresh dice
        }
    }

    function positionMs() {
        var base = np.progress_ms || 0
        if (np.playing && np.stamp) base += Date.now() - np.stamp * 1000
        return base + 250   // show the line a beat early, it feels on time
    }
    function lineAt(ms) {
        var lo = 0, hi = lines.length - 1, ans = -1
        while (lo <= hi) {
            var mid = (lo + hi) >> 1
            if (lines[mid].t <= ms) { ans = mid; lo = mid + 1 } else hi = mid - 1
        }
        return ans
    }
    function show(text) {
        if (current) current.leave()
        current = null
        if (text && text.length) {
            current = lineComponent.createObject(stage, { text: text, chaos: page.chaos, lineSeconds: page.lineSeconds })
        }
    }

    onLinesChanged: { index = -2; show("") }
    onActiveChanged: if (active) index = -2

    Timer {
        interval: 60; repeat: true
        running: page.active && page.synced
        onTriggered: {
            var i = page.lineAt(page.positionMs())
            if (i !== page.index) {
                page.index = i
                page.show(i >= 0 ? page.lines[i].text : "")
            }
        }
    }

    Component { id: lineComponent; LyricLine {} }
    Item { id: stage; anchors.fill: parent; anchors.bottomMargin: 60 }

    // Instrumental gap: three breathing dots.
    Row {
        anchors.centerIn: parent
        spacing: 26
        visible: page.gap || (page.synced && page.index < 0 && np.title)
        Repeater {
            model: 3
            Rectangle {
                required property int index
                width: 26; height: 26; radius: 13
                color: Theme.lyricAccents[index % Theme.lyricAccents.length]
                SequentialAnimation on scale {
                    loops: Animation.Infinite
                    PauseAnimation { duration: index * 180 }
                    NumberAnimation { from: 0.6; to: 1.25; duration: 520; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.25; to: 0.6; duration: 520; easing.type: Easing.InOutSine }
                    PauseAnimation { duration: (2 - index) * 180 }
                }
            }
        }
    }

    // No synced lyrics: song title floats gently instead.
    Column {
        anchors.centerIn: parent
        spacing: 18
        visible: !page.synced
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: np.title || "Nothing playing"
            font.family: Theme.uiFont; font.pixelSize: 84; font.weight: Font.Black
            color: Theme.ink
            width: Math.min(implicitWidth, page.width - 160); elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            SequentialAnimation on rotation {
                loops: Animation.Infinite; running: page.active
                NumberAnimation { to: 2; duration: 2600; easing.type: Easing.InOutSine }
                NumberAnimation { to: -2; duration: 2600; easing.type: Easing.InOutSine }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: ({ loading: "Finding lyrics…", instrumental: "Instrumental", plain: "No timed lyrics for this one", none: np.title ? "No lyrics found" : "Play something on Spotify" })[ori.lyricsStatus] || ""
            font.family: Theme.serifFont; font.italic: true; font.pixelSize: 38
            color: Theme.lyricAccents[1]
        }
    }

    // Footer: tiny track info + progress hairline.
    Item {
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.margins: 48
        height: 40
        visible: !!np.title
        Text {
            text: (np.title || "") + "  ·  " + (np.artist || "")
            font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.DemiBold
            color: Theme.muted
            width: parent.width * 0.6; elide: Text.ElideRight
        }
        Rectangle {
            anchors.bottom: parent.bottom; width: parent.width; height: 4; radius: 2; color: Theme.track
            Rectangle {
                id: fill
                height: parent.height; radius: 2; color: Theme.ink
                width: 0
                Timer {
                    interval: 500; repeat: true; triggeredOnStart: true; running: page.active
                    onTriggered: fill.width = np.duration_ms ? fill.parent.width * Math.min(1, page.positionMs() / np.duration_ms) : 0
                }
                Behavior on width { NumberAnimation { duration: 500 } }
            }
        }
    }

    // Tap: play/pause. Long press: back to Now Playing.
    MouseArea {
        anchors.fill: parent; z: -1
        onClicked: ori.run("music.play_pause", {})
        onPressAndHold: ori.go("music")
    }
}

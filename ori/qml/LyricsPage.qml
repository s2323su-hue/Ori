import QtQuick
import QtQuick.Effects
import "."

// Lyrics. This page does the timing; the look comes from one of the styles:
//   playful  - one line at a time, every line rolls its own animation (MorningBlues-ish)
//   type     - a big line typed out letter by letter
//   stage    - MorningBlues: album art moving like a music video, lines as posters
//   collage  - huge flat capitals top and bottom with the album cover in front, like a poster
// Swipe up/down or turn knob 2 to change style. Press knob 2 for the album-art backdrop.
Item {
    id: page
    property bool active: false
    readonly property var np: ori.nowPlaying
    readonly property var lines: ori.lyrics
    readonly property bool synced: ori.lyricsStatus === "ok"
    property int index: -1
    property real chaos: ori.lyricsTuning.chaos !== undefined ? ori.lyricsTuning.chaos : 1.0
    property real lineSeconds: ori.lyricsTuning.line_seconds || 3.2

    readonly property var styleNames: ({ stage: "Stage", collage: "Collage", playful: "Playful", type: "Typewriter" })
    readonly property bool gap: synced && index >= 0 && lines[index] !== undefined && lines[index].text === ""
    // How long the current line lasts (for sweeps and typing speed).
    readonly property real lineMs: {
        if (index < 0 || index + 1 >= lines.length) return 3000
        return Math.max(600, lines[index + 1].t - lines[index].t)
    }

    function knob(kind, dir) {
        if (kind === "turn") ori.run("ui.lyrics_style", { name: dir > 0 ? "next" : "previous" })
        else if (kind === "press") {
            if (ori.lyricsStyle === "stage" || ori.lyricsStyle === "collage") ori.run("ui.lyrics_backdrop", { name: "next" })
            else ori.run("ui.lyrics_artwork", {})
        }
    }

    function positionMs() {
        var base = np.progress_ms || 0
        if (np.playing && np.stamp) base += Date.now() - np.stamp * 1000
        return base + 250   // a beat early feels on time
    }
    function lineAt(ms) {
        var lo = 0, hi = lines.length - 1, ans = -1
        while (lo <= hi) {
            var mid = (lo + hi) >> 1
            if (lines[mid].t <= ms) { ans = mid; lo = mid + 1 } else hi = mid - 1
        }
        return ans
    }

    onLinesChanged: { index = -1; if (styleLoader.item) styleLoader.item.reset() }
    onActiveChanged: if (active && styleLoader.item) { styleLoader.item.reset(); index = -1 }

    Timer {
        interval: 60; repeat: true
        running: page.active && page.synced
        onTriggered: {
            var i = page.lineAt(page.positionMs())
            if (i !== page.index) page.index = i
        }
    }

    // ---------- optional album-art backdrop ----------
    Image {
        id: art
        anchors.fill: parent
        source: ori.lyricsArtwork ? (np.artwork || "") : ""
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(200, 200)
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: art
        visible: ori.lyricsArtwork && art.status === Image.Ready
        blurEnabled: true; blur: 1.0; blurMax: 64
        saturation: 0.3
        opacity: Theme.dark ? 0.45 : 0.35
    }

    // ---------- the style ----------
    Loader {
        id: styleLoader
        anchors.fill: parent
        anchors.bottomMargin: 60
        source: ({ playful: "LyricsPlayful.qml", type: "LyricsType.qml", stage: "LyricsStage.qml", collage: "LyricsStage.qml" })[ori.lyricsStyle] || "LyricsStage.qml"
        visible: page.synced
        onLoaded: {
            if (item.arrangement !== undefined) item.arrangement = ori.lyricsStyle === "collage" ? "collage" : "poster"
            item.page = page; item.reset()
        }
        opacity: status === Loader.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300 } }
    }
    Connections {
        target: ori
        function onLyricsStyleChanged() {
            styleBadge.show()
            // Stage and Collage share one engine, so switching between them just
            // changes its arrangement.
            var it = styleLoader.item
            if (it && it.arrangement !== undefined) {
                it.arrangement = ori.lyricsStyle === "collage" ? "collage" : "poster"
                it.reset()
            }
        }
    }

    // Instrumental gap: three music notes that bob and sway, out of step.
    Row {
        anchors.centerIn: parent
        spacing: 34
        visible: page.synced
                 && (page.gap || (page.index < 0 && !!np.title))
        Repeater {
            model: 3
            Icon {
                id: note
                required property int index
                name: index === 1 ? "notes" : "note"
                width: index === 1 ? 72 : 58; height: width
                color: Theme.lyricAccents[(index * 2) % Theme.lyricAccents.length]
                transform: Translate { id: bob }
                SequentialAnimation {
                    running: note.visible; loops: Animation.Infinite
                    PauseAnimation { duration: note.index * 220 }
                    SequentialAnimation {
                        loops: Animation.Infinite
                        ParallelAnimation {
                            NumberAnimation { target: bob; property: "y"; to: -22; duration: 520; easing.type: Easing.OutQuad }
                            NumberAnimation { target: note; property: "rotation"; to: note.index % 2 ? -12 : 12; duration: 520; easing.type: Easing.InOutSine }
                        }
                        ParallelAnimation {
                            NumberAnimation { target: bob; property: "y"; to: 0; duration: 620; easing.type: Easing.OutBounce }
                            NumberAnimation { target: note; property: "rotation"; to: 0; duration: 620; easing.type: Easing.InOutSine }
                        }
                        PauseAnimation { duration: 260 }
                    }
                }
            }
        }
    }

    // No synced lyrics: the title floats gently instead.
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

    // Style name, shown briefly when it changes.
    Item {
        id: styleBadge
        anchors.horizontalCenter: parent.horizontalCenter
        y: shown ? 28 : 8
        width: badgeRow.implicitWidth + 48; height: 58
        property bool shown: false
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Behavior on y { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }
        function show() { shown = true; badgeTimer.restart() }
        Timer { id: badgeTimer; interval: 1600; onTriggered: styleBadge.shown = false }
        Glass { anchors.fill: parent; radius: height / 2 }
        Row {
            id: badgeRow
            anchors.centerIn: parent
            spacing: 10
            Repeater {
                model: ["stage", "collage", "playful", "type"]
                Rectangle {
                    required property string modelData
                    width: 9; height: 9; radius: 4.5
                    anchors.verticalCenter: parent.verticalCenter
                    color: ori.lyricsStyle === modelData ? Theme.ink : Theme.track
                }
            }
            Text {
                id: badgeText
                text: page.styleNames[ori.lyricsStyle] || ""
                font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.ink
                leftPadding: 6
            }
        }
    }

    // Tap: play/pause. Swipe up/down: style. Long press: back to Now Playing.
    MouseArea {
        anchors.fill: parent; z: -1
        property real startY
        property bool swiped: false
        onPressed: function(m) { startY = m.y; swiped = false }
        onReleased: function(m) {
            if (Math.abs(m.y - startY) > 100) {
                swiped = true
                ori.run("ui.lyrics_style", { name: m.y < startY ? "next" : "previous" })
            }
        }
        onClicked: if (!swiped) ori.run("music.play_pause", {})
        onPressAndHold: ori.go("music")
    }
}

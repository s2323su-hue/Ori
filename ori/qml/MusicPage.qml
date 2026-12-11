import QtQuick
import "."
import QtQuick.Effects

Item {
    id: page
    readonly property var np: ori.nowPlaying
    readonly property bool hasTrack: np.title !== undefined && np.title !== ""
    property real progress: 0   // ms, interpolated between polls
    property bool browsing: false      // the Spotify browser is open over Now Playing
    onVisibleChanged: if (!visible) browsing = false

    function knob(kind, dir) {
        if (kind === "turn") ori.run("music.seek", { ms: Math.max(0, progress + dir * 10000) })
        else if (kind === "press") ori.run("music.next", {})
    }
    function fmt(ms) {
        var s = Math.max(0, Math.floor(ms / 1000))
        return Math.floor(s / 60) + ":" + ("0" + (s % 60)).slice(-2)
    }

    Timer {
        interval: 250; running: page.visible; repeat: true; triggeredOnStart: true
        onTriggered: {
            var base = np.progress_ms || 0
            if (np.playing && np.stamp) base += Date.now() - np.stamp * 1000
            page.progress = Math.min(np.duration_ms || 0, base)
        }
    }

    // Soft, blurred artwork wash behind everything — the "glass" mood.
    Image {
        id: wash
        anchors.fill: parent
        source: np.artwork || ""
        fillMode: Image.PreserveAspectCrop
        visible: false
        sourceSize: Qt.size(160, 160)
    }
    MultiEffect {
        anchors.fill: parent
        source: wash
        visible: wash.status === Image.Ready
        blurEnabled: true; blur: 1.0; blurMax: 64
        saturation: 0.2
        opacity: Theme.dark ? 0.35 : 0.28
        Behavior on opacity { NumberAnimation { duration: 600 } }
    }

    // Artwork.
    Item {
        id: artBox
        x: 80; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -30
        width: 500; height: 500
        scale: np.playing ? 1 : 0.93
        Behavior on scale { NumberAnimation { duration: 500; easing.type: Easing.OutBack } }
        Rectangle { id: artShadowShape; anchors.fill: parent; radius: 30; color: Theme.bg; visible: false }
        MultiEffect {
            anchors.fill: parent; source: artShadowShape
            shadowEnabled: true; shadowBlur: 1.0; shadowVerticalOffset: 24; shadowColor: Qt.rgba(0, 0, 0, Theme.dark ? 0.6 : 0.22)
        }
        Rectangle { anchors.fill: parent; radius: 30; color: Theme.glass; border.color: Theme.line }
        Image {
            id: art
            anchors.fill: parent
            source: np.artwork || ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(640, 640)
            asynchronous: true
            visible: false
        }
        Rectangle { id: artMask; anchors.fill: parent; radius: 30; visible: false; layer.enabled: true }
        MultiEffect { anchors.fill: parent; source: art; maskEnabled: true; maskSource: artMask; opacity: art.status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 400 } } }
        Icon { anchors.centerIn: parent; width: 90; height: 90; name: "play"; color: Theme.track; visible: art.status !== Image.Ready }
    }

    // Text + controls.
    Column {
        x: 660; width: parent.width - x - 80
        anchors.verticalCenter: artBox.verticalCenter
        spacing: 0

        Text {
            width: parent.width
            text: page.hasTrack ? np.title : statusText()
            function statusText() {
                switch (ori.spotifyStatus) {
                case "offline": return "No internet"
                case "needs_signin": return "Spotify needs signing in"
                case "rate_limited": return "Spotify is busy"
                case "soloist_signin": return "AI Clock speaker signed out"
                case "no_local_device": return "Can't find the AI Clock speaker in Spotify"
                default: return "Nothing playing"
                }
            }
            font.family: Theme.uiFont; font.pixelSize: 50; font.weight: Font.Bold
            color: Theme.ink
            elide: Text.ElideRight
            maximumLineCount: 2; wrapMode: Text.WordWrap
        }
        Item { width: 1; height: 10 }
        Text {
            width: parent.width
            text: page.hasTrack ? np.artist : "Play something from Spotify and pick “" + "AI Clock" + "”"
            font.family: Theme.uiFont; font.pixelSize: 28; font.weight: Font.Medium
            color: Theme.muted
            elide: Text.ElideRight
        }
        Item { width: 1; height: 44 }

        // Scrubber.
        Item {
            width: parent.width; height: 28
            visible: page.hasTrack
            Rectangle { id: trackBar; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 8; radius: 4; color: Theme.track }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: np.duration_ms ? trackBar.width * page.progress / np.duration_ms : 0
                height: 8; radius: 4; color: Theme.ink
                Behavior on width { NumberAnimation { duration: 250 } }
            }
            MouseArea {
                anchors.fill: parent; anchors.margins: -14
                onClicked: function(m) { ori.run("music.seek", { ms: Math.round(np.duration_ms * Math.max(0, Math.min(1, (m.x - 14) / trackBar.width))) }) }
            }
        }
        Item {
            width: parent.width; height: 34
            visible: page.hasTrack
            Text { text: page.fmt(page.progress); font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted; anchors.bottom: parent.bottom }
            Text { anchors.right: parent.right; anchors.bottom: parent.bottom; text: "-" + page.fmt((np.duration_ms || 0) - page.progress); font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted }
        }
        Item { width: 1; height: 36 }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 34
            Pill { icon: "prev"; width: 96; height: 96; iconSize: 40; onClicked: ori.run("music.previous", {}) }
            Pill { icon: np.playing ? "pause" : "play"; on: true; width: 120; height: 120; iconSize: 48; onClicked: ori.run("music.play_pause", {}) }
            Pill { icon: "next"; width: 96; height: 96; iconSize: 40; onClicked: ori.run("music.next", {}) }
        }
        Item { width: 1; height: 40 }

        // Volume.
        Row {
            width: parent.width
            spacing: 18
            Text { text: "Vol"; font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.muted; anchors.verticalCenter: parent.verticalCenter }
            Item {
                width: parent.width - 120; height: 40
                Rectangle { id: volBar; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 10; radius: 5; color: Theme.track }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: volBar.width * Math.min(1, ori.volume / ori.volumeMax); height: 10; radius: 5; color: Theme.ink
                    Behavior on width { NumberAnimation { duration: 160 } } }
                MouseArea {
                    anchors.fill: parent
                    function apply(x) { ori.run("volume.set", { level: Math.round(ori.volumeMax * Math.max(0, Math.min(1, x / volBar.width))) }) }
                    onPressed: function(m) { apply(m.x) }
                    onPositionChanged: function(m) { apply(m.x) }
                }
            }
            Text { text: ori.volume; font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted; anchors.verticalCenter: parent.verticalCenter }
        }
        Item { width: 1; height: 30 }
        Row {
            spacing: 14
            Pill { text: "Browse"; icon: "plus"; height: 54; fontSize: 19; on: true; onClicked: page.browsing = true }
            Pill { text: "Lyrics"; height: 54; fontSize: 19; onClicked: ori.go("lyrics") }
            // Jarvis DJ: a set from your music, with Jarvis talking between songs. Tap again to stop.
            Pill {
                id: djPill
                property bool starting: false
                text: ori.djOn ? "DJ on · Stop" : (starting ? "Starting…" : "Jarvis DJ")
                icon: "note"; iconSize: 20
                height: 54; fontSize: 19
                on: ori.djOn
                onClicked: {
                    if (!ori.djOn) { starting = true; djTimeout.restart() }
                    ori.run("music.dj", {})
                }
                Timer { id: djTimeout; interval: 12000; onTriggered: djPill.starting = false }
                Connections { target: ori; function onDjOnChanged() { djPill.starting = false } }
            }
            Pill { text: np.device ? "On " + np.device : "Spotify"; height: 54; fontSize: 19; visible: page.hasTrack }
        }
    }

    // Spotify browser, sliding up over Now Playing.
    Rectangle {
        anchors.fill: parent
        color: Theme.bg
        visible: browser.y < page.height
        y: browser.y
        z: 10
    }
    Loader {
        id: browser
        width: page.width; height: page.height
        y: page.browsing ? 0 : page.height
        z: 11
        active: page.browsing || y < page.height
        Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        sourceComponent: BrowseView { onCloseRequested: page.browsing = false }
    }
}

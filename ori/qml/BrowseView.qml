import QtQuick
import QtQuick.Effects
import "."

// Spotify browser: Home, Playlists, Liked, Search, plus album / artist / playlist
// pages. Tap to play on Ori; press and hold a song to add it to the queue.
Item {
    id: root
    signal closeRequested()
    property string tab: "home"
    property var history: []          // stack of opened detail uris
    readonly property string detailUri: history.length ? history[history.length - 1] : ""
    readonly property var b: ori.browse
    readonly property var current: detailUri ? b.detail : b[tab]

    function load(view) {
        if (view === "search") return   // search runs when you press search
        ori.run("spotify.browse", { view: view })
    }
    function open(card) {
        if (card.type === "track") { playTrack(card, card.context_uri || "", []); return }
        history = history.concat([card.uri])
        ori.run("spotify.browse", { view: "detail", uri: card.uri })
    }
    function back() {
        if (history.length) {
            var h = history.slice(0, -1); history = h
            if (h.length) ori.run("spotify.browse", { view: "detail", uri: h[h.length - 1] })
        } else root.closeRequested()
    }
    function playTrack(t, context, list) {
        var uris = []
        if (!context && list) for (var i = 0; i < list.length; i++) uris.push(list[i].uri)
        ori.run("spotify.play", { uri: t.uri, context_uri: context || "", uris: uris })
        ori.run("ui.toast", { text: "Playing " + t.name })
    }
    function playCard(card) {
        ori.run("spotify.play", { uri: card.uri })
        ori.run("ui.toast", { text: "Playing " + card.name })
    }
    function queue(t) {
        ori.run("spotify.queue", { uri: t.uri })
        ori.run("ui.toast", { text: "Added to queue: " + t.name })
    }
    function fmt(ms) { var s = Math.round(ms / 1000); return Math.floor(s / 60) + ":" + ("0" + s % 60).slice(-2) }

    Component.onCompleted: load("home")
    onTabChanged: { history = []; if (!b[tab] || b[tab].error) load(tab) }

    // ---------------- header ----------------
    Row {
        id: header
        x: 48; y: 30
        spacing: 12
        Pill {
            icon: "prev"; width: 56; height: 56; iconSize: 20
            onClicked: root.back()
        }
        Repeater {
            model: [["home", "Home"], ["playlists", "Playlists"], ["liked", "Liked"], ["search", "Search"]]
            Pill {
                required property var modelData
                text: modelData[1]; height: 56; fontSize: 19
                on: root.tab === modelData[0] && !root.detailUri
                onClicked: { root.history = []; root.tab = modelData[0] }
            }
        }
    }
    Text {
        anchors.right: parent.right; anchors.rightMargin: 56
        anchors.verticalCenter: header.verticalCenter
        text: ori.browse.loading ? "Loading…" : ""
        font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted
    }

    // ---------------- messages (sign-in needed, errors) ----------------
    Column {
        anchors.centerIn: parent
        spacing: 14
        width: 760
        visible: !!(root.current && root.current.error)
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            text: !root.current ? "" :
                  root.current.error === "scopes" ? "Ori needs permission to see your Spotify library" :
                  root.current.error === "signin" ? "Spotify isn't signed in" :
                  root.current.error === "forbidden" ? "Spotify doesn't allow this here" : "Couldn't load that"
            font.family: Theme.uiFont; font.pixelSize: 30; font.weight: Font.Black; color: Theme.ink
        }
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            text: !root.current ? "" :
                  (root.current.error === "scopes" || root.current.error === "signin")
                      ? "One-time step: on the Pi, run  ori-spotify-signin  and approve the new permissions."
                      : (root.current.message || "Check the internet connection and try again.")
            font.family: Theme.uiFont; font.pixelSize: 20; color: Theme.muted
        }
        Pill { anchors.horizontalCenter: parent.horizontalCenter; text: "Try again"; height: 56
               onClicked: root.detailUri ? ori.run("spotify.browse", { view: "detail", uri: root.detailUri }) : root.load(root.tab) }
    }

    // ---------------- content area ----------------
    Item {
        id: content
        x: 48; y: 108
        width: parent.width - 96
        height: parent.height - y - 110
        visible: !(root.current && root.current.error)
        clip: true

        // HOME
        Flickable {
            anchors.fill: parent
            visible: root.tab === "home" && !root.detailUri
            contentHeight: homeCol.height
            Column {
                id: homeCol
                width: parent.width
                spacing: 22
                Shelf { host: root; title: "Jump back in"; cards: (root.b.home || {}).recent || [] }
                Shelf { host: root; title: "Your top artists"; cards: (root.b.home || {}).artists || []; round: true }
                Shelf { host: root; title: "Your playlists"; cards: (root.b.home || {}).playlists || [] }
            }
        }

        // PLAYLISTS
        GridView {
            anchors.fill: parent
            visible: root.tab === "playlists" && !root.detailUri
            cellWidth: width / 5; cellHeight: 250
            model: (root.b.playlists || {}).items || []
            delegate: Item {
                required property var modelData
                width: GridView.view.cellWidth; height: GridView.view.cellHeight
                Card { anchors.horizontalCenter: parent.horizontalCenter; host: root; card: modelData }
            }
        }

        // LIKED
        TrackList { host: root;
            anchors.fill: parent
            visible: root.tab === "liked" && !root.detailUri
            tracks: (root.b.liked || {}).items || []
            context: ""
        }

        // SEARCH
        Item {
            anchors.fill: parent
            visible: root.tab === "search" && !root.detailUri
            Rectangle {
                id: searchBox
                width: parent.width; height: 64; radius: 32
                color: Theme.glass; border.color: Theme.line; border.width: 1
                Text {
                    x: 28; anchors.verticalCenter: parent.verticalCenter
                    text: query.text || "Songs, artists, albums, playlists"
                    font.family: Theme.uiFont; font.pixelSize: 24
                    font.weight: query.text ? Font.Bold : Font.Normal
                    color: query.text ? Theme.ink : Theme.muted
                }
                Item { id: query; property string text: "" }
                MouseArea { anchors.fill: parent; onClicked: searchKb.shown = true }
                Pill { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                       text: "Search"; height: 48; fontSize: 18; on: true
                       onClicked: { searchKb.shown = false; if (query.text) ori.run("spotify.browse", { view: "search", query: query.text }) } }
            }
            Flickable {
                anchors.top: searchBox.bottom; anchors.topMargin: 18
                width: parent.width; anchors.bottom: parent.bottom
                contentHeight: resultsCol.height
                Column {
                    id: resultsCol
                    width: parent.width; spacing: 18
                    TrackList { host: root; width: parent.width; height: Math.min(4, tracks.length) * 74; interactive: false
                                tracks: ((root.b.search || {}).tracks || []).slice(0, 4); context: ""; single: true }
                    Shelf { host: root; title: "Artists"; cards: (root.b.search || {}).artists || []; round: true }
                    Shelf { host: root; title: "Albums"; cards: (root.b.search || {}).albums || [] }
                    Shelf { host: root; title: "Playlists"; cards: (root.b.search || {}).playlists || [] }
                    TrackList { host: root; width: parent.width; height: Math.max(0, tracks.length) * 74; interactive: false
                                tracks: ((root.b.search || {}).tracks || []).slice(4); context: ""; single: true }
                }
            }
        }

        // DETAIL (album / artist / playlist / liked)
        Item {
            anchors.fill: parent
            visible: !!root.detailUri
            readonly property var d: root.b.detail || {}
            readonly property var head: d.head || {}
            Image {
                id: headArt
                width: 200; height: 200
                source: parent.head.image || ""
                fillMode: Image.PreserveAspectCrop; asynchronous: true
                sourceSize: Qt.size(400, 400)
                Rectangle { anchors.fill: parent; color: Theme.track; visible: headArt.status !== Image.Ready; radius: parent.parent.head.type === "artist" ? 100 : 18 }
            }
            Column {
                x: 228; width: parent.width - 228; spacing: 6
                anchors.verticalCenter: headArt.verticalCenter
                Text { text: (parent.parent.head.type || "").toUpperCase(); font.family: Theme.uiFont; font.pixelSize: 15; font.weight: Font.Bold; font.letterSpacing: 2; color: Theme.muted }
                Text { width: parent.width; text: parent.parent.head.name || ""; elide: Text.ElideRight
                       font.family: Theme.uiFont; font.pixelSize: 48; font.weight: Font.Black; color: Theme.ink }
                Text { text: parent.parent.head.sub || ""; font.family: Theme.uiFont; font.pixelSize: 22; color: Theme.muted }
                Item { width: 1; height: 8 }
                Row {
                    spacing: 12
                    Pill { icon: "play"; text: "Play"; height: 58; on: true; fontSize: 20
                           onClicked: {
                               var d = parent.parent.parent.d
                               if (d.context_uri) root.playCard({ uri: d.context_uri, name: (d.head || {}).name || "" })
                               else if (d.tracks && d.tracks.length) root.playTrack(d.tracks[0], "", d.tracks)
                           } }
                    Pill { text: "Shuffle"; height: 58; fontSize: 20
                           onClicked: {
                               ori.run("spotify.shuffle", { on: true })
                               var d = parent.parent.parent.d
                               if (d.context_uri) root.playCard({ uri: d.context_uri, name: (d.head || {}).name || "" })
                               else if (d.tracks && d.tracks.length) root.playTrack(d.tracks[Math.floor(Math.random() * d.tracks.length)], "", d.tracks)
                           } }
                }
            }
            Text {
                y: 220; width: parent.width; wrapMode: Text.WordWrap
                visible: !!parent.d.note
                text: parent.d.note || ""
                font.family: Theme.serifFont; font.italic: true; font.pixelSize: 22; color: Theme.muted
            }
            Shelf { host: root;
                y: 220; width: parent.width
                visible: (parent.d.albums || []).length > 0
                title: "Albums & singles"; cards: parent.d.albums || []
            }
            TrackList { host: root;
                y: 220; width: parent.width; height: parent.height - 220
                visible: (parent.d.tracks || []).length > 0
                tracks: parent.d.tracks || []
                context: parent.d.context_uri || ""
            }
        }
    }

    OriKeyboard {
        id: searchKb
        width: parent.width
        z: 20
        target: query
        y: shown ? parent.height - height : parent.height
        Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        onHideRequested: shown = false
        onAccepted: { shown = false; if (query.text) ori.run("spotify.browse", { view: "search", query: query.text }) }
    }

    // ---------------- building blocks ----------------
    component Card: Item {
        id: c
        property var host: null          // the BrowseView (inline components can't see its id)
        property var card: ({})
        property bool round: card.type === "artist"
        width: 196; height: 250
        scale: cma.pressed ? 0.95 : 1
        Behavior on scale { NumberAnimation { duration: 140 } }
        Rectangle { id: frame; x: 8; width: 180; height: 180; radius: c.round ? 90 : 16; color: Theme.track }
        Image {
            id: cover
            x: 8; width: 180; height: 180
            source: c.card.image || ""
            fillMode: Image.PreserveAspectCrop; asynchronous: true
            sourceSize: Qt.size(360, 360)
            visible: false
        }
        Rectangle { id: coverMask; x: 8; width: 180; height: 180; radius: frame.radius; visible: false; layer.enabled: true }
        MultiEffect {
            x: 8; width: 180; height: 180
            source: cover; maskEnabled: true; maskSource: coverMask
            visible: cover.status === Image.Ready
        }
        Text {
            x: 8; y: 190; width: 180
            text: c.card.name || ""; elide: Text.ElideRight
            horizontalAlignment: c.round ? Text.AlignHCenter : Text.AlignLeft
            font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.ink
        }
        Text {
            x: 8; y: 214; width: 180
            text: c.card.sub || ""; elide: Text.ElideRight
            horizontalAlignment: c.round ? Text.AlignHCenter : Text.AlignLeft
            font.family: Theme.uiFont; font.pixelSize: 15; color: Theme.muted
        }
        MouseArea {
            id: cma
            anchors.fill: parent
            onClicked: c.host.open(c.card)
            onPressAndHold: c.card.type === "track" ? c.host.queue(c.card) : c.host.playCard(c.card)
        }
    }

    component Shelf: Column {
        id: shelf
        property var host: null
        property string title: ""
        property var cards: []
        property bool round: false
        width: parent ? parent.width : 0
        spacing: 10
        visible: cards.length > 0
        Text { text: shelf.title; font.family: Theme.uiFont; font.pixelSize: 26; font.weight: Font.Black; color: Theme.ink }
        ListView {
            width: shelf.width; height: 250
            orientation: ListView.Horizontal
            spacing: 6; clip: true
            model: shelf.cards
            delegate: Card { required property var modelData; host: shelf.host; card: modelData; round: shelf.round || modelData.type === "artist" }
        }
    }

    component TrackList: ListView {
        id: tl
        property var host: null
        property var tracks: []
        property string context: ""
        property bool single: false        // search results: play just that song
        model: tracks
        clip: true
        spacing: 4
        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool playing: ori.nowPlaying.track_id === modelData.id
            width: tl.width; height: 70
            Rectangle {
                anchors.fill: parent; radius: 14
                color: rma.pressed ? Theme.track : (row.playing ? Theme.glass : "transparent")
            }
            Image {
                x: 10; anchors.verticalCenter: parent.verticalCenter
                width: 52; height: 52
                source: row.modelData.image || ""; asynchronous: true
                fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(104, 104)
            }
            Column {
                x: 78; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 170
                Text { width: parent.width; text: row.modelData.name; elide: Text.ElideRight
                       font.family: Theme.uiFont; font.pixelSize: 21; font.weight: Font.Bold
                       color: row.playing ? Theme.accent : Theme.ink }
                Text { width: parent.width; text: row.modelData.sub; elide: Text.ElideRight
                       font.family: Theme.uiFont; font.pixelSize: 16; color: Theme.muted }
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter
                text: row.modelData.ms ? tl.host.fmt(row.modelData.ms) : ""
                font.family: Theme.uiFont; font.pixelSize: 16; color: Theme.muted
            }
            MouseArea {
                id: rma
                anchors.fill: parent
                onClicked: tl.single ? tl.host.playTrack(row.modelData, "", [row.modelData])
                                     : tl.host.playTrack(row.modelData, tl.context, tl.tracks)
                onPressAndHold: tl.host.queue(row.modelData)
            }
        }
    }
}

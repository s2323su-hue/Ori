import QtQuick
import QtQuick.Effects
import "."

// Style "stage" (MorningBlues): the album art fills the screen in muted, filmic
// colour and moves like a camera (slow push-ins, the odd cut), and each lyric
// line lands on top as a poster: stacked, split top/bottom, tucked in a corner,
// or plain ink on a washed-out frame.
Item {
    id: stage
    property var page: null
    readonly property int index: page ? page.index : -1
    readonly property string artwork: page && page.np ? (page.np.artwork || "") : ""
    property var current: null
    property string layout: "stack"
    property int linesSinceCut: 0
    property string arrangement: "poster"     // "poster" (Stage) or "collage"
    property var pieces: []
    property var recentCells: []
    clip: true

    function pickLayout() {
        var r = Math.random()
        return r < 0.42 ? "stack" : r < 0.62 ? "split" : r < 0.78 ? "corner" : "plain"
    }
    function reset() {
        if (current) current.leave()
        current = null
        for (var i = 0; i < pieces.length; i++) pieces[i].leave()
        pieces = []; recentCells = []
        shot(true)
    }
    onIndexChanged: {
        if (!page) return
        if (arrangement === "collage") { addPiece(); return }
        if (current) current.leave()
        current = null
        var text = index >= 0 && page.lines[index] ? page.lines[index].text : ""
        if (!text.length) return
        var l = pickLayout()
        if (l === layout && Math.random() < 0.5) l = pickLayout()    // fewer repeats
        layout = l
        current = lineComponent.createObject(lines, { text: text, layout: l, chaos: page.chaos || 1 })
        // camera: a hard cut every few lines, otherwise a new slow move
        linesSinceCut++
        if (linesSinceCut >= 3 + Math.floor(Math.random() * 3)) { linesSinceCut = 0; shot(true) }
        else shot(false)
    }
    onArtworkChanged: shot(true)

    // Collage: each line lands in a different ninth of the screen, tilted and sized
    // its own way; older lines step back and fade fast; at most three on screen.
    function addPiece() {
        var text = index >= 0 && page.lines[index] ? page.lines[index].text : ""
        if (!text.length) return
        var keep = []
        for (var i = 0; i < pieces.length; i++) {
            var age = pieces.length - i
            if (age >= 3) pieces[i].leave()       // only the newest three stay
            else { pieces[i].age = age; pieces[i].z = 100 - age; keep.push(pieces[i]) }
        }
        var cell, tries = 0
        do { cell = Math.floor(Math.random() * 9); tries++ } while (recentCells.indexOf(cell) >= 0 && tries < 25)
        recentCells = recentCells.concat([cell]).slice(-4)
        var cw = width / 3, ch = height / 3
        var w = width * (0.30 + Math.random() * 0.2)
        keep.push(lineComponent.createObject(lines, {
            text: text, layout: "collage", z: 100,
            px: (cell % 3) * cw + (Math.random() - 0.35) * cw * 0.6,
            py: Math.floor(cell / 3) * ch + (Math.random() - 0.35) * ch * 0.5,
            pieceW: w, tilt: (Math.random() * 18 - 9) * (page.chaos || 1),
            accentFill: Math.random() < 0.3, accentIdx: index, chaos: page.chaos || 1
        }))
        pieces = keep
        if (++linesSinceCut >= 4) { linesSinceCut = 0; shot(true) } else shot(false)
    }

    // ---------------- the backdrop behind the words ----------------
    // plain = clean paper; cassette / mic / mine = real photos; cover = the album art.
    readonly property string backdrop: ori.lyricsBackdrop || "plain"
    readonly property var photos: (ori.backdropPhotos || {})[backdrop] || []
    readonly property bool isCover: backdrop === "cover" && art.status === Image.Ready
    readonly property bool isScene: photos.length > 0 && backdrop !== "cover"
    property string photo: ""
    // the tint: sage-grey like the reference, a little deeper in dark mode
    readonly property color tint: Theme.dark ? "#5f7772" : "#9cb3ac"
    function pickPhoto() {
        if (!photos.length) { photo = ""; return }
        var p = photos[Math.floor(Math.random() * photos.length)]
        if (photos.length > 1 && p === photo) p = photos[(photos.indexOf(p) + 1) % photos.length]
        photo = p
    }
    onBackdropChanged: { pickPhoto(); shot(true) }
    onPhotosChanged: pickPhoto()

    Rectangle {
        anchors.fill: parent
        color: stage.backdrop === "cover" ? "#0d0d10" : Theme.bg
        Behavior on color { ColorAnimation { duration: 500 } }
    }
    Item {
        id: camera
        width: parent.width; height: parent.height
        transformOrigin: Item.Center
        visible: stage.backdrop !== "plain"
        Image {
            id: art
            anchors.fill: parent
            source: stage.backdrop === "cover" ? stage.artwork : ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(1280, 1280)
            asynchronous: true
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: art
            visible: stage.isCover
            saturation: -0.75                 // mostly black & white, a hint of colour
            contrast: 0.15
            brightness: Theme.dark ? -0.12 : 0.05
        }
        Image {
            id: scene
            anchors.fill: parent
            source: stage.isScene ? stage.photo : ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(1600, 1000)
            asynchronous: true
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: scene
            visible: stage.isScene && scene.status === Image.Ready
            // MorningBlues look: one soft tint over a black-and-white photo, gentle
            // contrast and lifted shadows, so the object reads and the rest is calm
            saturation: -1
            colorization: Theme.red ? 0.6 : 0.42
            colorizationColor: Theme.red ? "#ff453a" : stage.tint
            contrast: -0.18
            brightness: Theme.dark ? -0.38 : 0.08
        }
    }
    // Veil so the words always read over album art; heavier for the plain-ink layout.
    Rectangle {
        anchors.fill: parent
        color: stage.layout === "plain" ? (Theme.dark ? "#000000" : "#f4f3ef") : "#000000"
        opacity: !stage.isCover ? (stage.isScene ? (stage.layout === "plain" ? 0.5 : 0.0) : 0)
                 : stage.layout === "plain" ? 0.72 : (Theme.dark ? 0.32 : 0.18)
        Behavior on opacity { NumberAnimation { duration: 600 } }
        Behavior on color { ColorAnimation { duration: 600 } }
    }
    // Soft haze over photos, lighter at the top like a studio backdrop.
    Rectangle {
        anchors.fill: parent
        visible: stage.isScene
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.dark ? Qt.rgba(0, 0, 0, 0.25) : Qt.rgba(1, 1, 1, 0.28) }
            GradientStop { position: 1.0; color: Theme.dark ? Qt.rgba(0, 0, 0, 0.1) : Qt.rgba(1, 1, 1, 0.08) }
        }
    }
    // Soft vignette at top and bottom, like a film frame (album art only).
    Rectangle {
        anchors.fill: parent
        visible: stage.isCover
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.35) }
            GradientStop { position: 0.25; color: "transparent" }
            GradientStop { position: 0.75; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.4) }
        }
    }
    // A quick dip to black on hard cuts.
    Rectangle { id: cutFlash; anchors.fill: parent; color: "#000000"; opacity: 0 }

    // Camera moves: a new framing (zoom + position) eased in over several seconds.
    readonly property bool moving: ori.lyricsTuning.backdrop_motion === true   // off: the background stays still
    function shot(cut) {
        if (backdrop === "plain" || !moving) { move.stop(); camera.scale = 1; camera.x = 0; camera.y = 0; return }
        var s = isScene ? 1.05 + Math.random() * 0.2 : 1.08 + Math.random() * 0.32
        var maxX = (s - 1) * width / 2, maxY = (s - 1) * height / 2
        var tx = (Math.random() * 2 - 1) * maxX, ty = (Math.random() * 2 - 1) * maxY
        move.stop()
        if (cut) {
            if (isScene) pickPhoto()
            camera.scale = s + 0.06; camera.x = tx; camera.y = ty
            if (!isScene || Math.random() < 0.5) flash.restart()
            moveScale.to = s; moveX.to = tx * 0.7; moveY.to = ty * 0.7
        } else {
            moveScale.to = s; moveX.to = tx; moveY.to = ty
        }
        move.start()
    }
    ParallelAnimation {
        id: move
        NumberAnimation { id: moveScale; target: camera; property: "scale"; duration: 9000; easing.type: Easing.InOutSine }
        NumberAnimation { id: moveX; target: camera; property: "x"; duration: 9000; easing.type: Easing.InOutSine }
        NumberAnimation { id: moveY; target: camera; property: "y"; duration: 9000; easing.type: Easing.InOutSine }
    }
    SequentialAnimation {
        id: flash
        NumberAnimation { target: cutFlash; property: "opacity"; from: 0.55; to: 0; duration: 380; easing.type: Easing.OutQuad }
    }

    Item { id: lines; anchors.fill: parent }
    Component { id: lineComponent; PosterLine {} }
}

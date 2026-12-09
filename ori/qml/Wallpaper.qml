import QtQuick
import QtQuick.Effects
import "."

// The wallpaper behind every page, for Liquid Glass.
//   ori.wallpaper: off | forest | album | photo | auto
//   auto  = the album art while music plays, otherwise your photo, otherwise the forest.
// The picture is drawn sharp at the back with a soft veil over it (so text stays readable),
// and blurred ONCE into `frosted`, which every glass panel and the glass digits sample.
// Loaded through a Loader in Main.qml, so a problem here can't stop Ori starting.
Item {
    id: wall
    anchors.fill: parent

    property date now: new Date()
    Timer { interval: 60000; running: true; repeat: true; onTriggered: wall.now = new Date() }

    readonly property string art: (ori.nowPlaying && ori.nowPlaying.playing && ori.nowPlaying.artwork) ? ori.nowPlaying.artwork : ""
    readonly property real hour: now.getHours() + now.getMinutes() / 60
    readonly property string scene: ori.night ? "night"
        : hour >= 5.5 && hour < 9 ? "morning" : hour >= 9 && hour < 17 ? "day"
        : hour >= 17 && hour < 19.5 ? "sunset" : "night"
    readonly property string forestUrl: Qt.resolvedUrl("../assets/forest/" + scene + ".jpg")
    readonly property string mode: ori.wallpaper || "auto"
    readonly property string picture: {
        if (mode === "off") return ""
        if (mode === "album") return art || ""
        if (mode === "photo") return ori.wallpaperPhoto || ""
        if (mode === "forest") return forestUrl
        return art || ori.wallpaperPhoto || forestUrl            // auto
    }
    readonly property bool isArt: picture !== "" && picture === art
    readonly property bool showing: picture !== "" && (shown.status === Image.Ready || other.status === Image.Ready)

    Component.onCompleted: {
        shown.source = picture        // the first picture (later ones arrive through onPictureChanged)
        Theme.backdrop = frosted
        Theme.wallOn = Qt.binding(function() { return wall.showing })
    }
    Component.onDestruction: { Theme.backdrop = null; Theme.wallOn = false }

    // Two images that cross-fade when the picture changes (song, time of day).
    property bool flip: false
    onPictureChanged: { flip = !flip; (flip ? other : shown).source = picture }
    Item {
        id: sharp
        anchors.fill: parent
        visible: false            // drawn through the two effects below
        Image {
            id: shown
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: true
            sourceSize.width: 1280; sourceSize.height: 800
            opacity: !wall.flip && status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutQuad } }
        }
        Image {
            id: other
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: true
            sourceSize.width: 1280; sourceSize.height: 800
            opacity: wall.flip && status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutQuad } }
        }
    }

    // What you see: the picture (album art is shown blurred, it's tiny and would look soft
    // sharp anyway), under a veil so text on top stays readable.
    MultiEffect {
        anchors.fill: parent
        visible: wall.picture !== ""
        source: sharp
        blurEnabled: wall.isArt
        blur: 1.0
        blurMax: 64
        saturation: wall.isArt ? 0.25 : 0.0
    }
    Rectangle {
        anchors.fill: parent
        visible: wall.picture !== ""
        color: Theme.red ? Qt.rgba(0, 0, 0, 0.82) : Theme.dark ? Qt.rgba(0, 0, 0, 0.38) : Qt.rgba(1, 1, 1, 0.30)
        Behavior on color { ColorAnimation { duration: 600 } }
    }

    // The frosted copy every glass surface samples: blurred once, not per panel.
    MultiEffect {
        id: frosted
        anchors.fill: parent
        z: -1                     // kept visible (so it stays up to date) but underneath the picture
        layer.enabled: true
        source: sharp
        blurEnabled: true
        blur: 1.0
        blurMax: 64
        saturation: 0.15
        brightness: Theme.dark ? -0.05 : 0.08
    }
}

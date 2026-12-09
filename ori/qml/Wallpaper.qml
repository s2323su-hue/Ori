import QtQuick
import QtQuick.Effects
import "."

// The wallpaper behind every page, for Liquid Glass.
//   ori.wallpaper: off | soft | forest | album | photo | auto
//   soft  = big, blurred glows of your clock palette's colours (Apple-style abstract)
//   auto  = your photos (shuffling), otherwise soft. Album art only when you pick "album".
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
    // Only the Liquid Glass theme has a wallpaper; there, "off" still means the soft glows.
    readonly property string mode: ori.style !== "glass" ? "off"
                                 : (!ori.wallpaper || ori.wallpaper === "off") ? "soft" : ori.wallpaper
    readonly property string picture: {
        if (mode === "off") return ""
        if (mode === "album") return art || ""
        if (mode === "photo") return ori.wallpaperPhoto || "soft"
        if (mode === "forest") return forestUrl
        if (mode === "soft") return "soft"
        return ori.wallpaperPhoto || "soft"                        // auto
    }
    readonly property bool isArt: picture !== "" && picture === art
    readonly property bool isSoft: picture === "soft"
    readonly property bool showing: isSoft || (picture !== "" && (shown.status === Image.Ready || other.status === Image.Ready))

    Component.onCompleted: {
        if (!isSoft) shown.source = picture   // the first picture (later ones arrive through onPictureChanged)
        Theme.backdrop = frosted
        Theme.lensBackdrop = seen
        Theme.wallOn = Qt.binding(function() { return wall.showing })
    }
    Component.onDestruction: { Theme.backdrop = null; Theme.lensBackdrop = null; Theme.wallOn = false }

    // Two images that cross-fade when the picture changes (song, time of day).
    property bool flip: false
    onPictureChanged: { if (isSoft) return; flip = !flip; (flip ? other : shown).source = picture }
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
            opacity: !wall.isSoft && !wall.flip && status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutQuad } }
        }
        Image {
            id: other
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: true
            sourceSize.width: 1280; sourceSize.height: 800
            opacity: !wall.isSoft && wall.flip && status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutQuad } }
        }

        // Soft: a calm base and four big glows in the clock palette's colours. They drift to
        // new spots once a minute over a few seconds (still the rest of the time, so the
        // Pi isn't re-blurring every frame).
        Rectangle {
            id: softLayer
            anchors.fill: parent
            opacity: wall.isSoft ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 1200 } }
            color: Theme.dark ? "#0b0d14" : "#eef1f6"
            property int seed: 0
            Timer { interval: 60000; repeat: true; running: wall.isSoft; onTriggered: softLayer.seed++ }
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    readonly property var spots: [[0.12, 0.18], [0.78, 0.12], [0.22, 0.82], [0.86, 0.74],
                                                  [0.50, 0.45], [0.05, 0.55], [0.62, 0.92], [0.95, 0.35]]
                    readonly property var spot: spots[(index * 2 + softLayer.seed) % spots.length]
                    width: softLayer.width * (index % 2 ? 0.62 : 0.78); height: width; radius: width / 2
                    x: softLayer.width * spot[0] - width / 2
                    y: softLayer.height * spot[1] - height / 2
                    color: Theme.digits[index]
                    opacity: Theme.dark ? 0.55 : 0.45
                    Behavior on x { NumberAnimation { duration: 6000; easing.type: Easing.InOutSine } }
                    Behavior on y { NumberAnimation { duration: 6000; easing.type: Easing.InOutSine } }
                    Behavior on color { ColorAnimation { duration: 1500 } }
                }
            }
        }
    }

    // What you see: the picture (album art is shown blurred, it's tiny and would look soft
    // sharp anyway), under a veil so text on top stays readable. Kept as one layer so the
    // glass digits can look *through* it (they bend exactly what's behind them).
    Item {
        id: seen
        anchors.fill: parent
        layer.enabled: Theme.lensBackdrop === seen
    MultiEffect {
        anchors.fill: parent
        visible: wall.picture !== ""
        source: sharp
        blurEnabled: wall.isArt || wall.isSoft
        blur: 1.0
        blurMax: 64
        saturation: wall.isArt ? 0.25 : 0.0
    }
    Rectangle {
        anchors.fill: parent
        visible: wall.picture !== ""
        color: Theme.red ? Qt.rgba(0, 0, 0, 0.82)
             : wall.isSoft ? (Theme.dark ? Qt.rgba(0, 0, 0, 0.15) : Qt.rgba(1, 1, 1, 0.12))
             : Theme.dark ? Qt.rgba(0, 0, 0, 0.38) : Qt.rgba(1, 1, 1, 0.30)
        Behavior on color { ColorAnimation { duration: 600 } }
    }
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

import QtQuick
import "."

// Watch: big tiles that open YouTube, Netflix or Disney+ full-screen in Chromium.
// Press knob 1 (or say "close") to come back to Ori.
Item {
    id: page
    property int focusIdx: 0
    readonly property var apps: [
        { id: "youtube", name: "YouTube",  note: "Scroll like on a phone", tint: "#ff3b30", drm: false },
        { id: "youtube_tv", name: "YouTube TV", note: "Big screen · QR sign-in", tint: "#ff6b5e", drm: false },
        { id: "netflix", name: "Netflix",  note: "Shows & films",    tint: "#e50914", drm: true },
        { id: "disney",  name: "Disney+",  note: "Disney, Pixar, Marvel", tint: "#1f6feb", drm: true }
    ]
    readonly property bool hasBrowser: ori.appsStatus.browser === true
    readonly property bool hasDrm: ori.appsStatus.drm === true

    // knob 2: turn = pick a tile, press = open it
    function knob(kind, dir) {
        if (kind === "turn") focusIdx = (focusIdx + dir + apps.length) % apps.length
        else if (kind === "press") open(apps[focusIdx].id)
    }
    function open(id) {
        var r = ori.run("app.open", { name: id })
        if (r.say && r.say.indexOf("Opening") !== 0) ori.run("ui.toast", { text: r.say })
    }

    Text {
        x: 64; y: 48
        text: "Watch"
        font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink
    }
    Text {
        x: 66; y: 116
        text: "Press knob 1 to come back to Ori"
        font.family: Theme.serifFont; font.italic: true; font.pixelSize: 28; color: Theme.accent
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 200
        spacing: 22
        Repeater {
            model: page.apps
            delegate: Item {
                id: tile
                required property var modelData
                required property int index
                readonly property bool focused: page.focusIdx === index
                readonly property bool blocked: !page.hasBrowser || (modelData.drm && !page.hasDrm)
                width: 262; height: 380
                scale: ma.pressed ? 0.96 : (focused ? 1.03 : 1)
                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }

                Glass { anchors.fill: parent; radius: 36 }
                // Soft colour wash in the service's colour.
                Rectangle {
                    anchors.fill: parent; radius: 36
                    opacity: Theme.dark ? 0.35 : 0.18
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: tile.modelData.tint }
                        GradientStop { position: 1.0; color: "#00" + tile.modelData.tint.substring(1) }
                    }
                }
                Rectangle {
                    anchors.fill: parent; radius: 36; color: "transparent"
                    border.width: tile.focused ? 3 : 0; border.color: Theme.ink
                }
                // Play badge.
                Rectangle {
                    x: 34; y: 34; width: 84; height: 84; radius: 42
                    color: tile.modelData.tint
                    Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: 4; width: 38; height: 38; name: "play"; color: "#ffffff" }
                }
                Text {
                    x: 34; anchors.bottom: parent.bottom; anchors.bottomMargin: 96
                    text: tile.modelData.name
                    font.family: Theme.uiFont; font.pixelSize: 40; font.weight: Font.Black; color: Theme.ink
                    width: parent.width - 60; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 28
                }
                Text {
                    x: 36; anchors.bottom: parent.bottom; anchors.bottomMargin: 56
                    width: parent.width - 70; elide: Text.ElideRight
                    text: tile.blocked ? (page.hasBrowser ? "Needs Widevine (see README)" : "Needs Chromium (see README)") : tile.modelData.note
                    font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.DemiBold
                    color: tile.blocked ? Theme.lyricAccents[0] : Theme.muted
                }
                MouseArea { id: ma; anchors.fill: parent; onClicked: { page.focusIdx = tile.index; page.open(tile.modelData.id) } }
            }
        }
    }

    // Google won't let anyone sign in inside Ori, so this opens real Chromium to sign
    // in; when you close it (knob 1), Ori copies the sign-in into its YouTube.
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 610
        spacing: 16
        visible: webEngineAvailable && pyProfile !== null
        Pill {
            text: "Sign in to YouTube"; icon: "plus"; height: 60; fontSize: 20
            onClicked: { var r = ori.run("app.signin", {}); if (r.say) ori.run("ui.toast", { text: r.say }) }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "Opens Google's sign-in · press knob 1 when done"
            font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted
        }
    }

    // While an app is open Ori sits underneath; show what's running in case it's visible.
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 120
        visible: ori.app !== ""
        text: "Opening " + (ori.app === "disney" ? "Disney+" : ori.app === "netflix" ? "Netflix" : ori.app === "youtube_tv" ? "YouTube TV" : "YouTube") + "…"
        font.family: Theme.uiFont; font.pixelSize: 24; font.weight: Font.Bold; color: Theme.muted
    }
}

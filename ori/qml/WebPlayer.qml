import QtQuick
import QtWebEngine
import "."

// Built-in player for YouTube / Netflix / Disney+. Fills the screen; a small glass
// "back" pill floats top-left (knob 1 also closes). The web view only exists while
// an app is open, so it uses no memory the rest of the time.
Item {
    id: player
    readonly property bool open: ori.app !== "" && ori.appMode === "builtin"
    visible: opacity > 0
    opacity: open ? 1 : 0
    z: 40
    Behavior on opacity { NumberAnimation { duration: 250 } }

    Rectangle { anchors.fill: parent; color: "#000000" }

    WebEngineProfile {
        id: watchProfile
        storageName: "ori-watch"                     // keeps you signed in
        offTheRecord: false
        persistentCookiesPolicy: WebEngineProfile.ForcePersistentCookies
        httpCacheType: WebEngineProfile.DiskHttpCache
        httpUserAgent: ori.webAgent
    }

    Loader {
        id: viewLoader
        anchors.fill: parent
        active: player.open
        sourceComponent: WebEngineView {
            id: view
            profile: watchProfile
            url: ori.appUrl
            backgroundColor: "#000000"
            settings.playbackRequiresUserGesture: false
            settings.fullScreenSupportEnabled: true
            settings.pluginsEnabled: true
            settings.showScrollBars: false
            // The view already fills the screen, so just say yes to "full screen".
            onFullScreenRequested: function(request) { request.accept() }
            // Links that try to open new windows stay in this view.
            onNewWindowRequested: function(request) { view.url = request.requestedUrl }
            onLoadingChanged: function(info) {
                if (info.status === 3 && info.errorCode !== 0)      // 3 = load failed
                    ori.run("ui.toast", { text: "Couldn't load the page" })
            }
            Component.onCompleted: progress.view = view
        }
    }

    // Thin loading line along the top.
    Rectangle {
        id: progress
        property var view: null
        readonly property real p: view ? view.loadProgress / 100 : 0
        height: 3; width: parent.width * p
        color: Theme.lyricAccents[1]
        opacity: view && view.loading ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
        Behavior on width { NumberAnimation { duration: 200 } }
    }

    // Back pill: bright for a few seconds, then fades so it doesn't sit on the video.
    Item {
        id: back
        x: 20; y: 18
        width: 132; height: 52
        property bool lit: true
        opacity: lit || ma.pressed ? 1 : 0.28
        Behavior on opacity { NumberAnimation { duration: 400 } }
        Timer { id: dimTimer; interval: 4000; running: player.open; onTriggered: back.lit = false }
        Connections {
            target: player
            function onOpenChanged() { if (player.open) { back.lit = true; dimTimer.restart() } }
        }
        Rectangle {
            anchors.fill: parent; radius: height / 2
            color: Qt.rgba(0.08, 0.08, 0.1, 0.72)
            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.18)
        }
        Row {
            anchors.centerIn: parent
            spacing: 8
            Icon { name: "prev"; width: 18; height: 18; color: "#ffffff"; anchors.verticalCenter: parent.verticalCenter }
            Text { text: "Ori"; color: "#ffffff"; font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.Bold
                   anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea {
            id: ma
            anchors.fill: parent; anchors.margins: -10
            onClicked: {
                if (!back.lit) { back.lit = true; dimTimer.restart(); return }   // first tap just wakes it
                ori.run("app.close", {})
            }
        }
    }
}

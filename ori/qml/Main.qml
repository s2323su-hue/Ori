import QtQuick
import "."
import QtQuick.Window

Window {
    id: win
    width: 1280
    height: 800
    visible: true
    visibility: Window.FullScreen
    title: "Ori"
    color: Theme.bg
    Behavior on color { ColorAnimation { duration: 600 } }

    readonly property var pageOrder: ["clock", "music", "lyrics", "rooms", "buses", "watch", "calendar", "tasks", "alarms", "focus", "wardrobe"]
    property bool dockVisible: true

    function stepPage(dir) {
        var i = pageOrder.indexOf(ori.page)
        i = (i + dir + pageOrder.length) % pageOrder.length
        ori.go(pageOrder[i])
        poke()
    }
    function poke() { dockVisible = true; dockTimer.restart() }
    function pageItem(name) {
        return ({ clock: clockPage, music: musicPage, lyrics: lyricsPage, rooms: roomsPage, buses: busesPage, watch: watchPage,
                  calendar: calendarPage, tasks: tasksPage, alarms: alarmsPage, focus: focusPage,
                  wardrobe: wardrobeLoader.item })[name]
    }

    // Dock hides itself on the full-screen pages (clock, lyrics) after a while.
    Timer {
        id: dockTimer
        interval: 5000
        running: true
        onTriggered: if (ori.page === "clock" || ori.page === "lyrics") win.dockVisible = false
    }
    Connections {
        target: ori
        function onPageChanged() { win.poke() }
        function onKnob(knob, kind, dir) {
            if (knob === 1 && kind === "turn") win.stepPage(dir)
            else if (knob === 1 && kind === "press") {
                if (appsLoader.item && appsLoader.item.open) appsLoader.item.open = false
                else { ori.go("clock"); win.poke() }
            }
            else if (knob === 2) { var p = win.pageItem(ori.page); if (p && p.knob) p.knob(kind, dir) }
        }
        function onToast(text) { toast.show(text) }
        function onPowerMenu() { power.open = true }
        function onShowApps() { if (appsLoader.item) appsLoader.item.open = !appsLoader.item.open }
    }

    component PageSlot: Item {
        property string name
        anchors.fill: parent
        opacity: ori.page === name ? 1 : 0
        scale: ori.page === name ? 1 : 0.985
        visible: opacity > 0.01
        enabled: ori.page === name
        Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
    }

    // Wallpaper for Liquid Glass. Loaded by name, so if it ever fails Ori carries on without it.
    Loader {
        id: wallpaperLayer
        anchors.fill: parent
        source: "Wallpaper.qml"
        visible: !(ori.app !== "" && ori.appMode === "builtin")
        onStatusChanged: if (status === Loader.Error) console.warn("wallpaper unavailable; glass without it")
    }

    Item {
        id: pages
        anchors.fill: parent
        // Nothing to see under a video app, so don't spend the Pi's power drawing it.
        visible: !(ori.app !== "" && ori.appMode === "builtin")

        PageSlot { name: "clock";  ClockPage { id: clockPage; anchors.fill: parent } }
        PageSlot { name: "music";  MusicPage { id: musicPage; anchors.fill: parent } }
        PageSlot { name: "lyrics"; LyricsPage { id: lyricsPage; anchors.fill: parent; active: ori.page === "lyrics" } }
        PageSlot { name: "rooms";  RoomsPage { id: roomsPage; anchors.fill: parent } }
        PageSlot { name: "buses"; BusesPage { id: busesPage; anchors.fill: parent } }
        PageSlot { name: "watch"; WatchPage { id: watchPage; anchors.fill: parent } }
        PageSlot { name: "calendar"; CalendarPage { id: calendarPage; anchors.fill: parent } }
        PageSlot { name: "tasks"; TasksPage { id: tasksPage; anchors.fill: parent } }
        PageSlot { name: "alarms"; AlarmsPage { id: alarmsPage; anchors.fill: parent } }
        PageSlot { name: "focus"; FocusPage { id: focusPage; anchors.fill: parent } }
        // Loaded separately, so a problem in the Wardrobe page can never stop Ori starting.
        PageSlot { name: "wardrobe"
            Loader { id: wardrobeLoader; anchors.fill: parent; source: "WardrobePage.qml"
                     onStatusChanged: if (status === Loader.Error) console.warn("wardrobe page failed to load") } }

        // Horizontal swipe anywhere changes page; taps still reach buttons.
        DragHandler {
            id: swipe
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            property real startX: 0
            onActiveChanged: {
                if (active) startX = centroid.position.x
                else {
                    var dx = centroid.position.x - startX
                    if (Math.abs(dx) > 140) win.stepPage(dx < 0 ? 1 : -1)
                }
            }
        }
        TapHandler { onTapped: win.poke() }
    }

    Dock {
        id: dock
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: win.dockVisible ? 24 : -height - 10
        opacity: win.dockVisible ? 1 : 0
        pages: win.pageOrder
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 420; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
        Behavior on opacity { NumberAnimation { duration: 300 } }
        onPicked: function(name) { ori.go(name); win.poke() }
        onAppsTapped: { if (appsLoader.item) appsLoader.item.open = true; win.poke() }
    }

    VolumePill { anchors.horizontalCenter: parent.horizontalCenter; y: 22 }
    // App view: every page as an icon. Loaded by name, so it can't stop Ori starting.
    Loader {
        id: appsLoader
        anchors.fill: parent
        z: 30
        source: "AppGrid.qml"
        onLoaded: item.pages = Qt.binding(function() { return win.pageOrder })
        Connections {
            target: appsLoader.item
            ignoreUnknownSignals: true
            function onPicked(name) { ori.go(name); win.poke() }
        }
    }
    Toast { id: toast; anchors.horizontalCenter: parent.horizontalCenter; y: 22 }
    VoiceOverlay { anchors.fill: parent }
    AlarmOverlay { anchors.fill: parent }
    PowerMenu { id: power; anchors.fill: parent }

    // ---------- video apps ----------
    // A full-screen Ori stays above new windows, so Ori steps aside while YouTube,
    // Netflix or Disney+ is open, and comes back when the app closes (knob 1).
    // Built-in player (only loaded if this Qt has a web engine).
    Loader { anchors.fill: parent; z: 40; source: webEngineAvailable ? "WebPlayer.qml" : "" }

    // Chromium mode: Ori steps aside so the browser isn't hidden behind it.
    Timer { id: hideForApp; interval: 1200; onTriggered: if (ori.app !== "" && ori.appMode === "chromium") win.hide() }
    Connections {
        target: ori
        function onAppChanged() {
            if (ori.app === "") {
                hideForApp.stop(); win.showFullScreen(); win.raise(); win.requestActivate()
            } else if (ori.appMode === "chromium") {
                hideForApp.restart()
            }
        }
    }

    // ---------- night dimming ----------
    // The screen has no hardware dimmer, so a black veil sits over everything.
    // A tap (or knob 1/2) lifts it for a little while; that first tap doesn't press anything.
    property bool awake: false
    readonly property bool dimmed: ori.night && !awake && !ori.ringing.kind
    Timer { id: wakeTimer; interval: (ori.nightSettings.wake_seconds || 20) * 1000; onTriggered: win.awake = false }
    function wake() { if (ori.night) { awake = true; wakeTimer.restart() } }
    Connections {
        target: ori
        function onKnob(knob, kind, dir) { win.wake() }
        function onNightChanged() { win.awake = false; if (ori.night) { ori.go("clock"); win.dockVisible = false } }
    }
    Rectangle {
        anchors.fill: parent
        z: 1000
        color: "#000000"
        opacity: win.dimmed ? (ori.nightSettings.dim !== undefined ? ori.nightSettings.dim : 0.6) : 0
        visible: opacity > 0.001
        Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutQuad } }
        MouseArea {
            anchors.fill: parent
            enabled: win.dimmed
            onPressed: win.wake()
        }
    }
    // Tap the screen at night and this appears for a few seconds: one tap ends night mode
    // until tomorrow night (the clock face editor can turn the schedule off for good).
    Pill {
        z: 1001
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top; anchors.topMargin: 22
        visible: opacity > 0.01
        opacity: ori.night && win.awake && !ori.ringing.kind ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300 } }
        height: 54; fontSize: 18
        icon: "sun"; iconSize: 20
        text: "Turn off night mode"
        onClicked: ori.run("ui.night", { mode: "off" })
    }
}

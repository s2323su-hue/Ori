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
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.bottom: keyboard.top
        active: player.open
        sourceComponent: WebEngineView {
            id: view
            profile: pyProfile ? pyProfile : watchProfile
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
            Component.onCompleted: {
                progress.view = view; player.view = view
                player.installScripts(view)
            }
        }
    }

    // ---------- keep video light enough for the Pi ----------
    // The Pi 5 decodes YouTube's formats on the CPU. This tells the page that AV1,
    // anything above 720p, and anything above 30 fps aren't supported, so YouTube
    // picks a stream the Pi can play smoothly. Limits come from ori.toml [apps].
    readonly property string videoCapScript: "(function(){if(window.__oriCap)return;window.__oriCap=true;" +
        "var MW=" + (ori.appsStatus.max_width || 1280) + ",MH=" + (ori.appsStatus.max_height || 720) + ",MF=" + (ori.appsStatus.max_fps || 30) + ";" +
        "function bad(t){t=String(t||'');if(/av01|av1/i.test(t))return true;" +
        "var w=/width=(\\d+)/.exec(t),h=/height=(\\d+)/.exec(t),f=/framerate=(\\d+)/.exec(t);" +
        "return (w&&+w[1]>MW)||(h&&+h[1]>MH)||(f&&+f[1]>MF);}" +
        "if(window.MediaSource&&MediaSource.isTypeSupported){var o=MediaSource.isTypeSupported.bind(MediaSource);" +
        "MediaSource.isTypeSupported=function(t){return bad(t)?false:o(t);};}" +
        "var c=HTMLMediaElement.prototype.canPlayType;HTMLMediaElement.prototype.canPlayType=function(t){return bad(t)?'':c.call(this,t);};" +
        "if(navigator.mediaCapabilities&&navigator.mediaCapabilities.decodingInfo){var d=navigator.mediaCapabilities.decodingInfo.bind(navigator.mediaCapabilities);" +
        "navigator.mediaCapabilities.decodingInfo=function(cfg){var v=cfg&&cfg.video;" +
        "if(v&&(bad(v.contentType)||v.width>MW||v.height>MH||v.framerate>MF))return Promise.resolve({supported:false,smooth:false,powerEfficient:false});" +
        "return d(cfg);};}})()"

    // Install the page helpers so they run before YouTube's own code.
    function installScripts(view) {
        try {
            var cap = WebEngine.script()
            cap.name = "ori-video-cap"
            cap.sourceCode = videoCapScript
            cap.injectionPoint = WebEngineScript.DocumentCreation
            cap.worldId = WebEngineScript.MainWorld
            cap.runsOnSubFrames = true
            view.userScripts.insert(cap)
        } catch (e) {
            console.warn("couldn't install video cap: " + e)
            view.runJavaScript(videoCapScript)
        }
    }

    // ---------- knobs as a remote ----------
    // Key presses are made inside the page with JavaScript (the TV apps listen for
    // these), rather than as fake system key events, which crashed Ori.
    readonly property var keyCodes: ({
        Up: ["ArrowUp", 38], Down: ["ArrowDown", 40], Left: ["ArrowLeft", 37], Right: ["ArrowRight", 39],
        Enter: ["Enter", 13], Back: ["Escape", 27]
    })
    function remote(name) {
        var k = keyCodes[name]
        if (!k || !view) return
        var js = "(function(){var t=document.activeElement||document.body;" +
            "['keydown','keyup'].forEach(function(type){" +
            "var e=new KeyboardEvent(type,{key:'" + k[0] + "',code:'" + k[0] + "',bubbles:true,cancelable:true});" +
            "Object.defineProperty(e,'keyCode',{get:function(){return " + k[1] + "}});" +
            "Object.defineProperty(e,'which',{get:function(){return " + k[1] + "}});" +
            "t.dispatchEvent(e);});})()"
        view.runJavaScript(js)
    }
    Connections {
        target: ori
        function onWebKey(name) { if (player.open) player.remote(name) }
    }

    // ---------- touch remote (YouTube TV) ----------
    // YouTube's TV version only understands remote buttons, so on it the screen
    // becomes a touchpad: swipe to move, tap to select, press and hold to go back.
    // Netflix and Disney+ are normal touch websites and don't get this.
    // Off by default now: with the LG-TV identity, taps click tiles directly.
    // Turn on with [apps] youtube_touchpad = true if taps stop working.
    readonly property bool touchRemote: open && ori.app === "youtube_tv" && ori.appsStatus.touchpad === true
    property bool hintShown: false
    onTouchRemoteChanged: if (touchRemote && !hintShown) { hintShown = true; ori.run("ui.toast", { text: "Swipe to move · tap to select · hold to go back" }) }

    MouseArea {
        id: pad
        anchors.fill: viewLoader
        z: 1
        enabled: player.touchRemote && !player.keyboardShown
        visible: enabled
        readonly property real step: 110        // px of finger travel per move
        property real ox: 0
        property real oy: 0
        property bool moved: false
        property bool held: false
        onPressed: function(m) { ox = m.x; oy = m.y; moved = false; held = false }
        onPositionChanged: function(m) {
            var dx = m.x - ox, dy = m.y - oy
            if (Math.abs(dx) >= step && Math.abs(dx) > Math.abs(dy)) {
                player.remote(dx > 0 ? "Right" : "Left"); ox = m.x; oy = m.y; moved = true
            } else if (Math.abs(dy) >= step && Math.abs(dy) >= Math.abs(dx)) {
                player.remote(dy > 0 ? "Down" : "Up"); ox = m.x; oy = m.y; moved = true
            }
        }
        onPressAndHold: if (!moved) { held = true; player.remote("Back") }
        onReleased: if (!moved && !held) player.remote("Enter")
        pressAndHoldInterval: 600

        // Little ripple where you touch, so it feels responsive.
        Rectangle {
            id: ripple
            width: 90; height: 90; radius: 45
            color: "transparent"; border.width: 3; border.color: Qt.rgba(1, 1, 1, 0.7)
            opacity: 0
            x: pad.mouseX - width / 2; y: pad.mouseY - height / 2
        }
        onPressedChanged: if (pressed) rippleAnim.restart()
        ParallelAnimation {
            id: rippleAnim
            NumberAnimation { target: ripple; property: "opacity"; from: 0.8; to: 0; duration: 500 }
            NumberAnimation { target: ripple; property: "scale"; from: 0.4; to: 1.3; duration: 500; easing.type: Easing.OutCubic }
        }
    }

    // ---------- swipe to scroll (YouTube TV) ----------
    // Touches go straight to the page, so the swipe detector lives in the page:
    // it watches the finger, turns swipes into arrow keys (like the knobs), and
    // leaves plain taps alone so they still click tiles.
    readonly property string swipeScript: "(function(){if(window.__oriSwipe)return;window.__oriSwipe=true;" +
        "try{document.documentElement.style.touchAction='none';}catch(e){}" +
        "var S=" + (ori.appsStatus.swipe_px || 70) + ",lx=0,ly=0,down=false,moved=false,axis=null,vx=0,vy=0,lt=0,glide=null;" +
        "function key(k,c){var t=document.activeElement||document.body;['keydown','keyup'].forEach(function(type){" +
        "var e=new KeyboardEvent(type,{key:k,code:k,bubbles:true,cancelable:true});" +
        "Object.defineProperty(e,'keyCode',{get:function(){return c}});Object.defineProperty(e,'which',{get:function(){return c}});" +
        "t.dispatchEvent(e);});}" +
        "function step(dir){if(dir==='u')key('ArrowUp',38);else if(dir==='d')key('ArrowDown',40);else if(dir==='l')key('ArrowLeft',37);else key('ArrowRight',39);}" +
        // finger down: stop any glide, start tracking
        "window.addEventListener('pointerdown',function(e){if(glide){clearTimeout(glide);glide=null;}" +
        "down=true;moved=false;axis=null;vx=vy=0;lx=e.clientX;ly=e.clientY;lt=e.timeStamp;},true);" +
        // finger moves: one step per S px along the locked axis; remember the speed
        "window.addEventListener('pointermove',function(e){if(!down)return;var dx=e.clientX-lx,dy=e.clientY-ly,dt=Math.max(1,e.timeStamp-lt);" +
        "vx=0.6*vx+0.4*(dx/dt);vy=0.6*vy+0.4*(dy/dt);" +
        "if(!axis&&(Math.abs(dx)>18||Math.abs(dy)>18))axis=Math.abs(dy)>=Math.abs(dx)?'v':'h';" +
        "if(axis==='v'&&Math.abs(dy)>=S){step(dy<0?'d':'u');ly=e.clientY;lx=e.clientX;moved=true;}" +
        "else if(axis==='h'&&Math.abs(dx)>=S){step(dx<0?'r':'l');lx=e.clientX;ly=e.clientY;moved=true;}" +
        "lt=e.timeStamp;},true);" +
        // finger up: a fast flick keeps gliding a few more steps, slowing down
        "window.addEventListener('pointerup',function(e){down=false;var v=axis==='v'?vy:vx;" +
        "if(axis&&Math.abs(v)>0.5){var n=Math.min(8,Math.round(Math.abs(v)*3)),dir=axis==='v'?(v<0?'d':'u'):(v<0?'r':'l'),gap=60;" +
        "moved=true;var go=function(){if(n--<=0){glide=null;return;}step(dir);gap*=1.25;glide=setTimeout(go,gap);};glide=setTimeout(go,gap);}" +
        "if(moved){e.stopPropagation();e.preventDefault();}},true);" +
        "window.addEventListener('pointercancel',function(){down=false;},true);" +
        "window.addEventListener('click',function(e){if(moved){e.stopPropagation();e.preventDefault();moved=false;}},true);" +
        "})()"
    // (Re)install it whenever YouTube is open; it does nothing if already there.
    Timer {
        interval: 1500; repeat: true; triggeredOnStart: true
        running: player.open && ori.app === "youtube_tv" && player.view !== null && !player.touchRemote
        onTriggered: player.view.runJavaScript(player.swipeScript)
    }

    // ---------- keyboard ----------
    property var view: null
    property bool typing: false          // a text box on the page has focus
    property bool forceKeyboard: false   // opened with the keyboard button
    readonly property bool keyboardShown: open && (typing || forceKeyboard)
    // Ask the page every half second whether a text box is focused.
    Timer {
        interval: 500; repeat: true; running: player.open && player.view !== null
        onTriggered: player.view.runJavaScript(
            "(function(){var e=document.activeElement;while(e&&e.shadowRoot&&e.shadowRoot.activeElement)e=e.shadowRoot.activeElement;" +
            "if(!e)return false;var t=e.tagName;if(t==='IFRAME')return 'frame';" +
            "if(t==='TEXTAREA'||e.isContentEditable)return true;" +
            "return t==='INPUT'&&!/^(button|submit|checkbox|radio|range|file|image|reset|color)$/i.test(e.type||'');})()",
            function(r) { if (r !== "frame") player.typing = (r === true) })
    }
    onOpenChanged: { typing = false; forceKeyboard = false }

    OriKeyboard {
        id: keyboard
        width: parent.width
        y: player.keyboardShown ? parent.height - height : parent.height
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        onHideRequested: { player.forceKeyboard = false; player.typing = false }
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

    // Keyboard button, top-right, for pages where Ori can't tell a box is focused.
    Item {
        anchors.right: parent.right; anchors.rightMargin: 20; y: 18
        width: 64; height: 52
        opacity: back.opacity
        Rectangle {
            anchors.fill: parent; radius: height / 2
            color: player.keyboardShown ? "#ffffff" : Qt.rgba(0.08, 0.08, 0.1, 0.72)
            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.18)
        }
        Text { anchors.centerIn: parent; text: "⌨"; font.pixelSize: 26; color: player.keyboardShown ? "#17161c" : "#ffffff" }
        MouseArea {
            anchors.fill: parent; anchors.margins: -10
            onClicked: { player.forceKeyboard = !player.keyboardShown; if (!player.forceKeyboard) player.typing = false; back.lit = true; dimTimer.restart() }
        }
    }

    // "Back" inside the app (same as Escape / a TV remote's back button).
    Item {
        id: appBack
        x: 20; y: 18
        width: 118; height: 52
        visible: player.open && ori.app === "youtube_tv"
        opacity: back.opacity
        Rectangle {
            anchors.fill: parent; radius: height / 2
            color: Qt.rgba(0.08, 0.08, 0.1, 0.72)
            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.18)
        }
        Text { anchors.centerIn: parent; text: "↩  Back"; color: "#ffffff"; font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.Bold }
        MouseArea {
            anchors.fill: parent; anchors.margins: -10
            onClicked: { player.remote("Back"); back.lit = true; dimTimer.restart() }
        }
    }

    // Back pill: bright for a few seconds, then fades so it doesn't sit on the video.
    Item {
        id: back
        x: 20; y: 18
        width: 140; height: 52
        visible: false          // knob 1 goes home; this item just keeps the shared fade timer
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
            Text { text: "Home"; color: "#ffffff"; font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.Bold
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

import QtQuick
import QtQuick.Effects
import "."

// Wardrobe: today's outfit as a flat-lay on the left (‹ › or swipe a piece to swap it),
// and on the right the stylist, your closet and saved looks. Clothes are added from a
// phone (aiclock.local:8790/wardrobe). Knob 2: turn = swap the top, press = shuffle.
// Data: ori.wardrobe (services/wardrobe.py); every action is a wardrobe.* command.
Item {
    id: page
    readonly property var wd: ori.wardrobe || ({})
    readonly property var items: wd.items || []
    readonly property var outfit: wd.outfit || ({})
    readonly property var counts: wd.counts || ({})
    readonly property var locks: wd.locks || ({})
    readonly property var savedLooks: wd.saved || []
    readonly property bool busy: wd.busy === true
    readonly property var byId: {
        var m = {}
        for (var i = 0; i < items.length; i++) m[items[i].id] = items[i]
        return m
    }
    readonly property color accent: Theme.digits[0]
    property string tab: "outfit"          // outfit | closet | saved | add
    property string view: "front"          // the board: front | side photos
    readonly property var match: wd.match || ({})
    readonly property var check: wd.check || ({})
    readonly property var looks: wd.looks || []
    property string filter: ""             // closet filter: "" or a category
    property int lastDir: 1                // which way the last swap slid
    property string sizing: ""             // the slot whose size bar is showing (tap a piece)
    readonly property var catLabel: ({ top: "Top", bottom: "Bottoms", shoes: "Shoes", acc: "Accessory" })
    readonly property var closetList: {
        var out = []
        for (var i = 0; i < items.length; i++) if (!filter || items[i].cat === filter) out.push(items[i])
        return out
    }

    function cycle(cat, dir) { lastDir = dir; ori.run("wardrobe.cycle", { cat: cat, dir: dir }) }
    function knob(kind, dir) {
        if (kind === "turn") cycle("top", dir)
        else if (kind === "press") ori.run("wardrobe.shuffle", {})
    }
    // Where each piece lies on the board: [x, y, width, height] as fractions, like the prototype's
    // flat-lay, reshaped for the wider board.
    function geo(slot) {
        if (view === "side")      // side on: everything narrower, stacked down the middle
            return slot === "hat" ? [0.37, 0.015, 0.26, 0.15]
                 : slot === "top" ? [0.26, 0.11, 0.46, 0.40]
                 : slot === "bottom" ? [0.30, 0.46, 0.38, 0.38]
                 : slot === "shoes" ? [0.26, 0.81, 0.46, 0.18]
                 : [0.74, 0.40, 0.22, 0.20]
        return slot === "hat" ? [0.33, 0.015, 0.34, 0.15]
             : slot === "top" ? [0.13, 0.12, 0.62, 0.40]
             : slot === "bottom" ? [0.20, 0.46, 0.48, 0.38]
             : slot === "shoes" ? [0.18, 0.81, 0.52, 0.18]
             : [0.73, 0.40, 0.25, 0.20]            // accessory
    }

    // ---------- header ----------
    Text {
        x: 64; y: 40
        text: "Wardrobe"
        font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink
    }

    // Front / Side
    Row {
        x: boardBox.x + boardBox.width - width; y: 52
        spacing: 8
        Pill { text: "Front"; height: 50; fontSize: 17; on: page.view === "front"; onClicked: page.view = "front" }
        Pill { text: "Side"; height: 50; fontSize: 17; on: page.view === "side"; onClicked: page.view = "side" }
    }

    // ---------- the board ----------
    Item {
        id: boardBox
        x: 48; y: 124; width: 580; height: 576
        Glass { anchors.fill: parent; radius: 36 }
        Item {
            id: board
            anchors.fill: parent; anchors.margins: 18

            Text {
                anchors.centerIn: parent
                visible: page.items.length === 0
                horizontalAlignment: Text.AlignHCenter
                text: "Nothing here yet.\nAdd clothes from your phone,\nor the starter pieces under Closet."
                font.family: Theme.uiFont; font.pixelSize: 20; color: Theme.muted; lineHeight: 1.2
            }

            Repeater {
                model: ["top", "bottom", "shoes", "acc"]
                Item {
                    id: slot
                    required property string modelData
                    readonly property string cat: modelData
                    readonly property var piece: page.byId[page.outfit[cat] || ""] || null
                    readonly property bool hat: piece !== null && piece.hat === true
                    readonly property var g: page.geo(hat ? "hat" : cat)
                    readonly property int pool: page.counts[cat] || 0
                    readonly property bool canCycle: (cat === "acc" ? pool + 1 : pool) > 1
                    readonly property bool small: cat === "acc"
                    readonly property bool sideShot: page.view === "side" && piece !== null && piece.sideUrl !== ""
                    readonly property string photo: piece === null ? "" : (sideShot ? piece.sideUrl : piece.url)
                    readonly property bool photoCut: piece !== null && (sideShot ? piece.sideCut : piece.cut)
                    // no side photo yet: the front photo, a little narrower, so the side board still reads
                    readonly property real squeeze: page.view === "side" && !sideShot ? 0.72 : 1
                    Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                    Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                    visible: piece !== null || pool > 0
                    x: board.width * g[0]; y: board.height * g[1]
                    width: board.width * g[2]; height: board.height * g[3]
                    z: cat === "acc" ? 4 : cat === "bottom" ? 2 : 3
                    rotation: hat ? 0 : cat === "top" ? -1 : cat === "bottom" ? 0.5 : cat === "acc" ? 3 : 0

                    // slide in when the piece changes
                    property real dx: 0
                    transform: Translate { x: slot.dx }
                    onPieceChanged: { slideIn.restart() }
                    ParallelAnimation {
                        id: slideIn
                        NumberAnimation { target: slot; property: "dx"; from: page.lastDir * 46; to: 0; duration: 340; easing.type: Easing.OutCubic }
                        NumberAnimation { target: slot; property: "opacity"; from: 0; to: 1; duration: 300 }
                    }

                    // The piece at its own size: tops and bottoms hang from the top of their spot
                    // (collar, waistband), shoes and accessories shrink to the middle.
                    Item {
                        id: art
                        anchors.fill: parent
                        readonly property real s: slot.piece ? (slot.piece.scale || 1) : 1
                        transform: Scale {
                            origin.x: art.width / 2
                            origin.y: slot.cat === "top" || slot.cat === "bottom" ? 0 : art.height / 2
                            xScale: art.s; yScale: art.s
                            Behavior on xScale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                            Behavior on yScale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        }
                    // a cut-out photo (or a starter drawing): lies on the board with a soft shadow
                    Image {
                        id: cutImg
                        anchors.fill: parent
                        visible: slot.photo !== "" && slot.photoCut
                        source: visible ? slot.photo : ""
                        transform: Scale { origin.x: cutImg.width / 2; xScale: slot.squeeze }
                        sourceSize.width: 520; sourceSize.height: 520
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                        layer.enabled: visible
                        layer.effect: MultiEffect {
                            shadowEnabled: true
                            shadowColor: "#3c2814"
                            shadowOpacity: Theme.dark ? 0.55 : 0.32
                            shadowBlur: 0.7
                            shadowVerticalOffset: 9
                            shadowHorizontalOffset: 2
                        }
                    }
                    // a photo with its background kept: a little white-bordered print
                    Rectangle {
                        visible: slot.photo !== "" && !slot.photoCut
                        anchors.centerIn: parent
                        width: rawImg.paintedWidth + 12; height: rawImg.paintedHeight + 12
                        transform: Scale { origin.x: (rawImg.paintedWidth + 12) / 2; xScale: slot.squeeze }
                        radius: 6
                        color: "#ffffff"
                        Image {
                            id: rawImg
                            anchors.centerIn: parent
                            width: slot.width - 12; height: slot.height - 12
                            source: parent.visible ? slot.photo : ""
                            sourceSize.width: 520; sourceSize.height: 520
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                        }
                    }
                    // no photo: a colour swatch with its name
                    Rectangle {
                        visible: slot.piece !== null && slot.photo === ""
                        anchors.centerIn: parent
                        width: parent.width * 0.78 * slot.squeeze; height: parent.height * 0.78
                        radius: 22
                        color: slot.piece ? slot.piece.color : "transparent"
                        Text {
                            anchors.fill: parent; anchors.margins: 10
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            wrapMode: Text.WordWrap
                            text: slot.piece ? slot.piece.name : ""
                            font.family: Theme.uiFont; font.pixelSize: slot.small ? 14 : 20; font.weight: Font.Bold
                            color: "#222222"
                        }
                    }
                    }   // art
                    // the size bar is showing for this piece
                    Rectangle {
                        anchors.fill: parent; anchors.margins: -6
                        radius: 18; color: "transparent"
                        border.width: 2; border.color: page.accent
                        visible: page.sizing === slot.cat && slot.piece !== null
                    }
                    // empty: "+ Top"
                    Rectangle {
                        visible: slot.piece === null
                        anchors.centerIn: parent
                        width: parent.width * 0.78; height: parent.height * 0.7
                        radius: 18
                        color: "transparent"
                        border.width: 2; border.color: Theme.line
                        Text {
                            anchors.centerIn: parent
                            text: "+ " + page.catLabel[slot.cat]
                            font.family: Theme.uiFont; font.pixelSize: slot.small ? 14 : 18
                            color: Theme.muted
                        }
                    }
                    // swipe a piece to swap it
                    MouseArea {
                        anchors.fill: parent
                        enabled: slot.piece !== null || slot.canCycle
                        preventStealing: true
                        property real sx: 0
                        onPressed: (mouse) => { sx = mouse.x }
                        onReleased: (mouse) => {
                            var d = mouse.x - sx
                            if (Math.abs(d) > 36) page.cycle(slot.cat, d < 0 ? 1 : -1)
                            else if (Math.abs(d) < 10 && slot.piece) { page.sizing = slot.cat; sizeTimer.restart() }
                        }
                    }
                    // ‹ › buttons
                    Repeater {
                        model: slot.canCycle ? [-1, 1] : []
                        Rectangle {
                            id: arrow
                            required property int modelData
                            readonly property real size: slot.small || slot.hat ? 38 : 52
                            width: size; height: size; radius: size / 2
                            x: modelData < 0 ? -size * 0.35 : slot.width - size * 0.65
                            y: (slot.height - size) / 2
                            rotation: -slot.rotation
                            z: 6
                            color: arrowMa.pressed ? "#ffffff" : Qt.rgba(1, 1, 1, 0.9)
                            Text {
                                anchors.centerIn: parent; anchors.verticalCenterOffset: -2
                                text: arrow.modelData < 0 ? "‹" : "›"
                                font.family: Theme.uiFont; font.pixelSize: arrow.size * 0.7; font.weight: Font.DemiBold
                                color: "#3b3027"
                            }
                            MouseArea { id: arrowMa; anchors.fill: parent; anchors.margins: -6; onClicked: page.cycle(slot.cat, arrow.modelData) }
                        }
                    }
                    // locked: a small badge
                    Rectangle {
                        visible: page.locks[slot.cat] === true && slot.piece !== null
                        x: 4; y: 4; z: 6
                        width: lockText.implicitWidth + 16; height: 26; radius: 13
                        color: page.accent
                        Text { id: lockText; anchors.centerIn: parent; text: "Locked"; font.family: Theme.uiFont; font.pixelSize: 12; font.weight: Font.Bold; color: "#ffffff" }
                    }
                }
            }
        }
    }

    // Size bar: tap a piece on the board, then make it smaller or bigger (remembered per piece).
    Timer { id: sizeTimer; interval: 7000; onTriggered: page.sizing = "" }
    Item {
        id: sizeBar
        readonly property var piece: page.sizing ? (page.byId[page.outfit[page.sizing] || ""] || null) : null
        visible: opacity > 0.01
        opacity: piece !== null ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        z: 20
        x: boardBox.x + (boardBox.width - width) / 2; y: boardBox.y + boardBox.height - height - 14
        width: sizeRow.width + 24; height: 64
        Glass { anchors.fill: parent; radius: 32; fill: Theme.dark ? "#2a2a30" : "#ffffff" }
        MouseArea { anchors.fill: parent; onPressed: sizeTimer.restart() }
        Row {
            id: sizeRow
            x: 12; anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Pill { text: "− Smaller"; height: 48; fontSize: 16
                   onClicked: { sizeTimer.restart(); if (sizeBar.piece) ori.run("wardrobe.resize", { id: sizeBar.piece.id, by: 1 / 1.1 }) } }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 76; horizontalAlignment: Text.AlignHCenter
                text: sizeBar.piece ? Math.round((sizeBar.piece.scale || 1) * 100) + "%" : ""
                font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.ink
            }
            Pill { text: "Bigger +"; height: 48; fontSize: 16
                   onClicked: { sizeTimer.restart(); if (sizeBar.piece) ori.run("wardrobe.resize", { id: sizeBar.piece.id, by: 1.1 }) } }
            Pill { text: "Reset"; height: 48; fontSize: 16
                   onClicked: { sizeTimer.restart(); if (sizeBar.piece) ori.run("wardrobe.resize", { id: sizeBar.piece.id }) } }
            Pill { text: "Done"; height: 48; fontSize: 16; on: true; onClicked: page.sizing = "" }
        }
    }

    // ---------- the right side ----------
    Item {
        id: side
        x: 660; y: 124; width: parent.width - 660 - 48; height: 576

        // tabs
        Row {
            id: tabs
            spacing: 10
            Pill { text: "Outfit"; height: 54; fontSize: 18; on: page.tab === "outfit"; onClicked: page.tab = "outfit" }
            Pill { text: "Closet  " + page.items.length; height: 54; fontSize: 18; on: page.tab === "closet"; onClicked: page.tab = "closet" }
            Pill { text: "Saved  " + page.savedLooks.length; height: 54; fontSize: 18; on: page.tab === "saved"; onClicked: page.tab = "saved" }
            Pill { text: "Add clothes"; icon: "plus"; iconSize: 18; height: 54; fontSize: 18; on: page.tab === "add"; onClicked: page.tab = "add" }
        }

        // ===== Outfit: why it works, shuffle, save, locks, the stylist =====
        Flickable {
            y: 76; width: parent.width; height: parent.height - 76
            visible: page.tab === "outfit"
            contentHeight: outfitCol.height + 10
            clip: true
            flickableDirection: Flickable.VerticalFlick
        Column {
            id: outfitCol
            width: parent.width
            spacing: 14

            Item {
                width: parent.width; height: Math.max(96, whyCol.implicitHeight + 36)
                Glass { anchors.fill: parent; radius: 24 }
                Rectangle { x: 18; y: 18; width: 4; height: parent.height - 36; radius: 2; color: page.accent }
                Column {
                    id: whyCol
                    x: 36; width: parent.width - 60; anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                // the stylist's looks: "Look 2 of 3" with ‹ ›
                Row {
                    visible: page.looks.length > 1
                    spacing: 10
                    Rectangle {
                        width: 38; height: 38; radius: 19; color: Theme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.06)
                        Text { anchors.centerIn: parent; anchors.verticalCenterOffset: -2; text: "‹"; font.pixelSize: 26; color: Theme.ink }
                        MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: ori.run("wardrobe.look", { dir: -1 }) }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Look " + ((page.wd.lookIndex || 0) + 1) + " of " + page.looks.length
                        font.family: Theme.uiFont; font.pixelSize: 15; font.weight: Font.Bold; font.letterSpacing: 1; color: Theme.muted
                    }
                    Rectangle {
                        width: 38; height: 38; radius: 19; color: Theme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.06)
                        Text { anchors.centerIn: parent; anchors.verticalCenterOffset: -2; text: "›"; font.pixelSize: 26; color: Theme.ink }
                        MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: ori.run("wardrobe.look", { dir: 1 }) }
                    }
                }
                Text {
                    id: whyText
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: page.wd.status ? page.wd.status : (page.wd.why || "Shuffle for a new look, or ask the stylist below.")
                    font.family: Theme.uiFont; font.pixelSize: 20; color: Theme.ink; lineHeight: 1.15
                    SequentialAnimation {
                        running: page.busy; loops: Animation.Infinite
                        onStopped: whyText.opacity = 1
                        NumberAnimation { target: whyText; property: "opacity"; to: 0.4; duration: 600 }
                        NumberAnimation { target: whyText; property: "opacity"; to: 1; duration: 600 }
                    }
                }
                // the instant match meter (no AI): how well the colours, formality and season go together
                Row {
                    visible: (page.match.label || "") !== ""
                    spacing: 10
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 150; height: 10; radius: 5
                        color: Theme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.07)
                        Rectangle {
                            width: parent.width * (page.match.score || 0) / 100; height: parent.height; radius: 5
                            color: (page.match.score || 0) >= 65 ? (Theme.dark ? "#5fd08c" : "#2f9e5a")
                                 : (page.match.score || 0) >= 45 ? (Theme.dark ? "#f2b84b" : "#c98a12") : (Theme.dark ? "#ff7a70" : "#d6453b")
                            Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                        }
                    }
                    Text { text: page.match.label || ""; font.family: Theme.uiFont; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.muted }
                }
                }
            }
            // the AI's match check of this outfit
            Item {
                visible: page.check.score !== undefined
                width: parent.width; height: visible ? checkCol.implicitHeight + 32 : 0
                Glass { anchors.fill: parent; radius: 24 }
                Rectangle {
                    x: 16; y: 16; width: 56; height: 56; radius: 28
                    color: (page.check.score || 0) >= 7 ? (Theme.dark ? "#5fd08c" : "#2f9e5a")
                         : (page.check.score || 0) >= 5 ? (Theme.dark ? "#f2b84b" : "#c98a12") : (Theme.dark ? "#ff7a70" : "#d6453b")
                    Text { anchors.centerIn: parent; text: page.check.score || ""; font.family: Theme.clockFont; font.pixelSize: 28; font.weight: Font.Bold; color: "#ffffff" }
                }
                Column {
                    id: checkCol
                    x: 86; y: 16; width: parent.width - 102
                    spacing: 6
                    Text { width: parent.width; elide: Text.ElideRight; text: page.check.verdict || "Match check"
                           font.family: Theme.uiFont; font.pixelSize: 19; font.weight: Font.Black; color: Theme.ink }
                    Text { width: parent.width; wrapMode: Text.WordWrap; text: page.check.notes || ""
                           font.family: Theme.uiFont; font.pixelSize: 15; color: Theme.muted; lineHeight: 1.1 }
                    Pill {
                        visible: (page.check.swap_id || "") !== ""
                        text: "Swap in the " + (page.check.swap_name || "").toLowerCase()
                        height: 44; fontSize: 15; on: true
                        onClicked: ori.run("wardrobe.check_apply", {})
                    }
                }
            }
            Row {
                spacing: 10
                Pill { text: "Shuffle"; height: 60; fontSize: 20; on: true; onClicked: ori.run("wardrobe.shuffle", {}) }
                Pill { text: "Save outfit"; height: 60; fontSize: 20; onClicked: ori.run("wardrobe.save", {}) }
                Pill {
                    text: page.wd.checking ? "Checking…" : "Check match"
                    height: 60; fontSize: 20
                    opacity: page.wd.checking ? 0.6 : 1
                    onClicked: if (!page.wd.checking) ori.run("wardrobe.check", {})
                }
            }
            Flow {
                width: parent.width; spacing: 8
                Repeater {
                    model: ["top", "bottom", "shoes", "acc"]
                    Pill {
                        id: lockPill
                        required property string modelData
                        visible: (page.outfit[modelData] || "") !== ""
                        text: (page.locks[modelData] ? "Locked: " : "Lock ") + page.catLabel[modelData].toLowerCase()
                        height: 46; fontSize: 16
                        on: page.locks[modelData] === true
                        onClicked: ori.run("wardrobe.lock", { cat: lockPill.modelData })
                    }
                }
            }
            Text { text: "ASK THE STYLIST"; font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5; color: Theme.muted }
            Flow {
                width: parent.width; spacing: 10
                Repeater {
                    model: ["Today's weather", "Smart casual", "Date night", "School", "Going out", "Comfy at home", "Rainy day", "Gym"]
                    Pill {
                        id: vibePill
                        required property string modelData
                        text: modelData; height: 52; fontSize: 17
                        opacity: page.busy ? 0.5 : 1
                        onClicked: if (!page.busy) ori.run("wardrobe.style", { vibe: vibePill.modelData === "Today's weather" ? "dressed right for today's weather" : vibePill.modelData })
                    }
                }
            }
            Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: "Or say “Jarvis, what should I wear?”, “dress me for a dinner”, “next look” or “does this match?”"
                font.family: Theme.uiFont; font.pixelSize: 16; color: Theme.muted
            }
        }
        }

        // ===== Closet: every piece; tap to wear it, × twice to remove =====
        Item {
            y: 76; width: parent.width; height: parent.height - 76
            visible: page.tab === "closet"
            Row {
                id: filters
                spacing: 8
                Repeater {
                    model: [{ v: "", t: "All" }, { v: "top", t: "Tops" }, { v: "bottom", t: "Bottoms" }, { v: "shoes", t: "Shoes" }, { v: "acc", t: "Accessories" }]
                    Pill {
                        id: fp
                        required property var modelData
                        text: modelData.t; height: 46; fontSize: 16
                        on: page.filter === modelData.v
                        onClicked: page.filter = fp.modelData.v
                    }
                }
            }
            GridView {
                id: grid
                y: 62; width: parent.width; height: parent.height - 62
                clip: true
                cellWidth: Math.floor(width / 4); cellHeight: 168
                model: page.closetList.length
                delegate: Item {
                    id: cell
                    required property int index
                    readonly property var piece: page.closetList[index] || ({})
                    readonly property bool wearing: page.outfit[piece.cat] === piece.id
                    property bool confirming: false
                    width: grid.cellWidth; height: grid.cellHeight
                    Item {
                        anchors.fill: parent; anchors.margins: 6
                        scale: cellMa.pressed ? 0.95 : 1
                        Behavior on scale { NumberAnimation { duration: 120 } }
                        Glass { anchors.fill: parent; radius: 20; fill: cell.wearing ? Theme.onTile : Theme.glass }
                        Image {
                            x: 10; y: 10; width: parent.width - 20; height: parent.height - 48
                            visible: cell.piece.url !== ""
                            source: visible ? cell.piece.url : ""
                            sourceSize.width: 240; sourceSize.height: 240
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                        }
                        Rectangle {
                            x: 18; y: 14; width: parent.width - 36; height: parent.height - 56; radius: 14
                            visible: cell.piece.url === ""
                            color: cell.piece.color || "#888888"
                        }
                        Text {
                            x: 10; width: parent.width - 20
                            anchors.bottom: parent.bottom; anchors.bottomMargin: 10
                            elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                            text: cell.piece.name || ""
                            font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.DemiBold
                            color: cell.wearing ? Theme.onTileInk : Theme.ink
                        }
                        MouseArea { id: cellMa; anchors.fill: parent; onClicked: ori.run("wardrobe.put", { id: cell.piece.id }) }
                        Rectangle {
                            anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 6
                            width: cell.confirming ? 78 : 30; height: 30; radius: 15
                            color: cell.confirming ? "#ff453a" : Qt.rgba(0, 0, 0, 0.5)
                            Text {
                                anchors.centerIn: parent
                                text: cell.confirming ? "Remove" : "×"
                                font.family: Theme.uiFont; font.pixelSize: cell.confirming ? 14 : 20; font.weight: Font.Bold
                                color: "#ffffff"
                            }
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -6
                                onClicked: {
                                    if (cell.confirming) { cell.confirming = false; ori.run("wardrobe.delete", { id: cell.piece.id }) }
                                    else { cell.confirming = true; undo.restart() }
                                }
                            }
                            Timer { id: undo; interval: 3000; onTriggered: cell.confirming = false }
                        }
                    }
                }
            }
            Column {
                anchors.centerIn: parent
                spacing: 14
                visible: page.items.length === 0
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Your closet is empty."
                       font.family: Theme.uiFont; font.pixelSize: 22; color: Theme.muted }
                Pill { anchors.horizontalCenter: parent.horizontalCenter; text: "Add starter pieces"; height: 56; fontSize: 18; on: true
                       onClicked: ori.run("wardrobe.starter", {}) }
            }
        }

        // ===== Saved looks =====
        ListView {
            y: 76; width: parent.width; height: parent.height - 76
            visible: page.tab === "saved"
            clip: true
            spacing: 12
            model: page.savedLooks.length
            delegate: Item {
                id: look
                required property int index
                readonly property var lk: page.savedLooks[index] || ({})
                width: ListView.view.width; height: 120
                Glass { anchors.fill: parent; radius: 24 }
                Row {
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Repeater {
                        model: look.lk.pieces || []
                        Item {
                            required property var modelData
                            width: 80; height: 92
                            Image {
                                anchors.fill: parent
                                visible: parent.modelData.url !== ""
                                source: visible ? parent.modelData.url : ""
                                sourceSize.width: 160; sourceSize.height: 160
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                            }
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 10; radius: 12
                                visible: parent.modelData.url === ""
                                color: parent.modelData.color || "#888888"
                            }
                        }
                    }
                }
                Column {
                    anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Pill { text: "Wear"; height: 44; fontSize: 16; on: true; onClicked: ori.run("wardrobe.wear", { index: look.index }) }
                    Pill { text: "Delete"; height: 44; fontSize: 16; onClicked: ori.run("wardrobe.unsave", { index: look.index }) }
                }
            }
            Text {
                anchors.centerIn: parent
                visible: page.savedLooks.length === 0
                horizontalAlignment: Text.AlignHCenter
                text: "No saved outfits yet.\nShuffle until you like one, then tap Save outfit."
                font.family: Theme.uiFont; font.pixelSize: 20; color: Theme.muted; lineHeight: 1.2
            }
        }

        // ===== Add clothes from a phone =====
        Item {
            y: 76; width: parent.width; height: addCol.height + 48
            visible: page.tab === "add"
            Glass { anchors.fill: parent; radius: 28 }
            Column {
                id: addCol
                x: 28; y: 24; width: parent.width - 56
                spacing: 10
                Text { text: "Add clothes from your phone"; font.family: Theme.uiFont; font.pixelSize: 26; font.weight: Font.Black; color: Theme.ink }
                Text {
                    width: parent.width; wrapMode: Text.WordWrap
                    text: "On the same Wi-Fi, type this into your phone's browser (with the http://)"
                    font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted
                }
                // The IP address first: phones (Android especially) are slow or fail with .local names.
                Text {
                    text: "http://" + ((ori.shareIp || "") !== "" ? ori.shareIp + "/wardrobe"
                                     : (ori.photoAddress || "aiclock.local:8790/photos").replace("/photos", "/wardrobe"))
                    font.family: Theme.uiFont; font.pixelSize: 26; font.weight: Font.Bold; color: page.accent
                }
                Text {
                    visible: (ori.shareIp || "") !== ""
                    text: "or http://" + (ori.photoAddress || "aiclock.local:8790/photos").replace("/photos", "/wardrobe")
                    font.family: Theme.uiFont; font.pixelSize: 16; color: Theme.muted
                }
                Text { text: "and type the code"; font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted }
                Text {
                    text: ori.photoCode
                    font.family: Theme.clockFont; font.pixelSize: 52; font.weight: Font.Bold; font.letterSpacing: 10
                    color: page.accent
                }
                Text {
                    width: parent.width; wrapMode: Text.WordWrap
                    text: "Lay each piece flat on a surface that contrasts with it and take a photo: the background is cut out on your phone, and Ori names and sorts it. New pieces appear here straight away."
                    font.family: Theme.uiFont; font.pixelSize: 16; color: Theme.muted; lineHeight: 1.15
                }
                Pill {
                    visible: (page.counts.top || 0) + (page.counts.bottom || 0) < 4
                    text: "Add starter pieces"; height: 50; fontSize: 17
                    onClicked: ori.run("wardrobe.starter", {})
                }
            }
        }
    }
}

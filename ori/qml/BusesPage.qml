import QtQuick
import "."

// Buses: favourite places across the top (tap to switch), the next bus large on
// the left, every bus at that stop on the right. Knob 2: turn = place,
// press = refresh. Data: ori.buses (services/buses.py).
Item {
    id: page
    readonly property var busData: ori.buses || ({})
    readonly property var places: busData.places || []
    readonly property var services: busData.services || []
    readonly property var hero: services.length ? services[0] : null
    readonly property var place: places.length ? places[busData.current || 0] : null
    readonly property color accent: Theme.digits[0]

    function knob(kind, dir) {
        if (kind === "turn" && places.length)
            ori.run("bus.select", { index: ((busData.current || 0) + dir + places.length) % places.length })
        else if (kind === "press") ori.run("bus.refresh", {})
    }
    function etaText(m) { return m === 0 ? "Arr" : m + " min" }
    function loadColor(l) {
        return l === "seats" ? (Theme.dark ? "#5fd08c" : "#2f9e5a")
             : l === "standing" ? (Theme.dark ? "#f2b84b" : "#c98a12")
             : l === "full" ? (Theme.dark ? "#ff7a70" : "#d6453b") : Theme.muted
    }
    readonly property string leaveText: {
        if (!hero || !place || !place.walk) return ""
        var leave = hero.eta - place.walk
        return leave < 0 ? "walk " + place.walk + " min, you may miss it"
             : leave <= 1 ? "walk " + place.walk + " min, leave now"
             : "walk " + place.walk + " min, leave in " + leave
    }

    // ---------- header ----------
    Text {
        x: 64; y: 40
        text: "Buses"
        font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink
    }
    Text {
        anchors.right: parent.right; anchors.rightMargin: 64; y: 62
        text: page.busData.status === "offline" ? "Offline"
            : page.busData.status === "error" ? "Can't reach LTA, retrying"
            : page.busData.updated >= 0 ? "Updated " + page.busData.updated + " s ago" : ""
        font.family: Theme.uiFont; font.pixelSize: 17; color: Theme.muted
    }

    // ---------- favourite places ----------
    Row {
        x: 64; y: 118; spacing: 12
        Repeater {
            model: page.places
            delegate: Item {
                id: chip
                required property var modelData
                required property int index
                readonly property bool picked: index === (page.busData.current || 0)
                width: chipRow.implicitWidth + 30; height: 60
                scale: chipMa.pressed ? 0.96 : 1
                Behavior on scale { NumberAnimation { duration: 140 } }
                Glass { anchors.fill: parent; radius: 30; fill: chip.picked ? Theme.onTile : Theme.glass; shadow: chip.picked || !Theme.dark }
                Row {
                    id: chipRow
                    x: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 12
                    Rectangle {
                        width: 44; height: 44; radius: 22
                        color: chip.picked ? page.accent : (Theme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.06))
                        Glyph { anchors.centerIn: parent; width: 22; height: 22; kind: chip.modelData.icon
                                ink: chip.picked ? "#ffffff" : Theme.ink }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text { text: chip.modelData.name; font.family: Theme.uiFont; font.pixelSize: 17; font.weight: Font.Bold
                               color: chip.picked ? Theme.onTileInk : Theme.ink }
                        Text { text: chip.modelData.soon || "…"; font.family: Theme.uiFont; font.pixelSize: 14
                               color: chip.picked ? "#5d5b66" : Theme.muted }
                    }
                }
                MouseArea { id: chipMa; anchors.fill: parent; onClicked: ori.run("bus.select", { index: chip.index }) }
            }
        }
    }

    // ---------- setup messages ----------
    Column {
        anchors.centerIn: parent
        spacing: 12
        visible: ["no_places", "no_key", "bad_key"].indexOf(page.busData.status) >= 0
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: page.busData.status === "no_places" ? "Add your bus stops"
                : page.busData.status === "no_key" ? "Add your LTA key" : "LTA didn't accept the key"
            font.family: Theme.serifFont; font.italic: true; font.pixelSize: 46; color: Theme.ink
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            horizontalAlignment: Text.AlignHCenter
            text: page.busData.status === "no_places"
                ? "In ~/.config/ori/ori.toml add a [[buses.places]] for each place:\nname = \"Home\", stop = \"83139\", walk = 4"
                : "Put LTA_KEY=... in ~/.config/ori/keys/lta.env\n(free from datamall.lta.gov.sg), then restart Ori."
            font.family: Theme.uiFont; font.pixelSize: 19; color: Theme.muted; lineHeight: 1.2
        }
    }

    // ---------- the next bus ----------
    Item {
        id: heroCard
        x: 64; y: 204; width: 520; height: 466
        visible: page.hero !== null
        Glass { anchors.fill: parent; radius: 32 }
        Row {
            x: 30; y: 28; spacing: 18
            Rectangle {
                width: Math.max(96, heroNo.implicitWidth + 32); height: 60; radius: 18; color: page.accent
                Text { id: heroNo; anchors.centerIn: parent; text: page.hero ? page.hero.no : ""
                       font.family: Theme.clockFont; font.pixelSize: 36; font.weight: Font.DemiBold; color: "#ffffff" }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: 330
                Text { width: parent.width; elide: Text.ElideRight
                       text: page.hero && page.hero.to ? "to " + page.hero.to : "Next bus"
                       font.family: Theme.uiFont; font.pixelSize: 22; font.weight: Font.Bold; color: Theme.ink }
                Text { width: parent.width; elide: Text.ElideRight
                       text: (page.busData.stopName || "Stop") + " · " + (page.busData.stopCode || "")
                       font.family: Theme.uiFont; font.pixelSize: 16; color: Theme.muted }
            }
        }
        Row {
            x: 30; y: 104; spacing: 12
            Text {
                id: etaBig
                text: page.hero ? (page.hero.eta === 0 ? "Arr" : page.hero.eta) : ""
                font.family: Theme.clockFont; font.pixelSize: 132; font.weight: Font.DemiBold; color: Theme.ink
            }
            Text {
                anchors.baseline: etaBig.baseline
                visible: !!page.hero && page.hero.eta > 0
                text: "min"
                font.family: Theme.clockFont; font.pixelSize: 44; color: Theme.muted
            }
        }
        Text {
            x: 30; y: 266; width: parent.width - 60; elide: Text.ElideRight
            text: {
                if (!page.hero) return ""
                var e = page.hero.etas, more = e.length > 2 ? "then " + e[1] + " and " + e[2] + " min"
                                              : e.length > 1 ? "then " + e[1] + " min" : "last one for now"
                return more + (page.leaveText ? " · " + page.leaveText : "")
            }
            font.family: Theme.uiFont; font.pixelSize: 19; color: Theme.muted
        }
        Flow {
            x: 30; anchors.bottom: parent.bottom; anchors.bottomMargin: 28; width: parent.width - 60; spacing: 10
            Chip { visible: !!(page.hero && page.hero.loadText); label: page.hero ? page.hero.loadText : ""; dot: page.loadColor(page.hero ? page.hero.load : "") }
            Chip { visible: !!(page.hero && page.hero.type); label: page.hero ? page.hero.type : "" }
            Chip { visible: !!(page.hero && page.hero.wheelchair); label: "Wheelchair" }
            Chip { visible: !!page.hero && !page.hero.live; label: "Scheduled time" }
        }
    }

    // ---------- every bus at this stop ----------
    Item {
        x: 608; y: 204; width: parent.width - 64 - x; height: 466
        visible: page.services.length > 0
        Glass { anchors.fill: parent; radius: 32 }
        Text { x: 28; y: 22; text: "AT THIS STOP"; font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold
               font.letterSpacing: 1; color: Theme.muted }
        ListView {
            id: list
            x: 28; y: 52; width: parent.width - 56; height: parent.height - 66
            clip: true; boundsBehavior: Flickable.StopAtBounds
            model: page.services.length
            delegate: Item {
                required property int index
                readonly property var s: page.services[index] || ({ no: "", to: "", eta: 0, etas: [], load: "", loadText: "" })
                width: list.width; height: 76
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line; opacity: 0.6 }
                Rectangle {
                    id: badge
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(72, no.implicitWidth + 24); height: 46; radius: 14
                    color: Theme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.06)
                    Text { id: no; anchors.centerIn: parent; text: s.no
                           font.family: Theme.clockFont; font.pixelSize: 24; font.weight: Font.DemiBold; color: Theme.ink }
                }
                Column {
                    anchors.left: badge.right; anchors.leftMargin: 18; anchors.right: times.left; anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    Text { width: parent.width; elide: Text.ElideRight; text: s.to ? "to " + s.to : "Bus " + s.no
                           font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.DemiBold; color: Theme.ink }
                    Row {
                        spacing: 6
                        Rectangle { width: 8; height: 8; radius: 4; anchors.verticalCenter: parent.verticalCenter
                                    color: page.loadColor(s.load); visible: s.loadText !== "" }
                        Text { text: s.loadText || ""; font.family: Theme.uiFont; font.pixelSize: 14; color: Theme.muted }
                    }
                }
                Column {
                    id: times
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    Text { anchors.right: parent.right; text: page.etaText(s.eta)
                           font.family: Theme.clockFont; font.pixelSize: 30; font.weight: Font.DemiBold; color: Theme.ink }
                    Text { anchors.right: parent.right; text: s.etas.slice(1).join(" · ") + (s.etas.length > 1 ? " min" : "")
                           font.family: Theme.uiFont; font.pixelSize: 14; color: Theme.muted }
                }
            }
        }
    }

    // ---------- small parts ----------
    component Chip: Rectangle {
        property string label: ""
        property color dot: "transparent"
        height: 38; radius: 19
        width: chipText.implicitWidth + (dot.a > 0 ? 44 : 28)
        color: Theme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.06)
        Rectangle { visible: parent.dot.a > 0; x: 14; anchors.verticalCenter: parent.verticalCenter
                    width: 10; height: 10; radius: 5; color: parent.dot }
        Text { id: chipText; anchors.verticalCenter: parent.verticalCenter; x: parent.dot.a > 0 ? 32 : 14
               text: parent.label; font.family: Theme.uiFont; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.ink }
    }

    // Simple line icons for places: home, school, pin (anything else).
    component Glyph: Canvas {
        property string kind: "pin"
        property color ink: "black"
        onKindChanged: requestPaint()
        onInkChanged: requestPaint()
        onPaint: {
            var g = getContext("2d"); g.reset()
            g.scale(width / 24, height / 24)
            g.strokeStyle = ink; g.lineWidth = 2; g.lineCap = "round"; g.lineJoin = "round"
            g.beginPath()
            if (kind === "home") {
                g.moveTo(3, 11); g.lineTo(12, 4); g.lineTo(21, 11); g.lineTo(21, 20); g.lineTo(15, 20); g.lineTo(15, 14)
                g.lineTo(9, 14); g.lineTo(9, 20); g.lineTo(3, 20); g.closePath()
            } else if (kind === "school") {
                g.moveTo(2, 9); g.lineTo(12, 4); g.lineTo(22, 9); g.lineTo(12, 14); g.closePath()
                g.moveTo(6, 11); g.lineTo(6, 16); g.quadraticCurveTo(12, 19.5, 18, 16); g.lineTo(18, 11)
            } else {
                g.moveTo(12, 21); g.bezierCurveTo(12, 21, 5, 14.8, 5, 9); g.arc(12, 9, 7, Math.PI, 0, false)
                g.bezierCurveTo(19, 14.8, 12, 21, 12, 21)
                g.moveTo(14.5, 9); g.arc(12, 9, 2.5, 0, Math.PI * 2, false)
            }
            g.stroke()
        }
    }
}

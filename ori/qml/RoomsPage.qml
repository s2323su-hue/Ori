import QtQuick
import "."

Item {
    id: page
    property int focusIndex: 0
    readonly property var lights: ori.devices.filter(function(d) { return d.category === "dd" || d.category === "light" })

    // knob 2: turn = brightness of all lights, press = all lights on/off
    function knob(kind, dir) {
        if (kind === "turn") setAllBrightness(avgBrightness() + dir * 8)
        else if (kind === "press") ori.run(anyOn() ? "lights.off" : "lights.on", {})
    }
    function anyOn() { for (var i = 0; i < lights.length; i++) if (lights[i].on) return true; return false }
    function avgBrightness() {
        var n = 0, sum = 0
        for (var i = 0; i < lights.length; i++) if (lights[i].brightness >= 0) { n++; sum += lights[i].brightness }
        return n ? sum / n : 50
    }
    function setAllBrightness(p) {
        p = Math.round(Math.max(1, Math.min(100, p)))
        for (var i = 0; i < lights.length; i++) if (lights[i].brightness >= 0) ori.run("device.brightness", { id: lights[i].id, percent: p })
    }

    Text {
        x: 64; y: 48
        text: "Rooms"
        font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink
    }
    Text {
        x: 66; y: 118
        text: ({ offline: "Offline", error: "Can't reach your smart home — retrying", loading: "Loading…",
                 not_configured: "Home Assistant isn't set up yet" })[ori.roomsStatus] || ""
        font.family: Theme.uiFont; font.pixelSize: 18; color: Theme.muted
    }

    // Scenes.
    Flickable {
        x: 64; y: 150; width: parent.width - 128; height: 70
        contentWidth: sceneRow.width; clip: true
        flickableDirection: Flickable.HorizontalFlick
        Row {
            id: sceneRow
            spacing: 14
            Repeater {
                model: ori.scenes
                Pill { required property var modelData; text: modelData.name; height: 66; fontSize: 20; onClicked: ori.run("scene.run", { id: modelData.id }) }
            }
        }
    }

    // Device tiles, Apple Home style: icon in a circle, name and state beside it.
    // White when on, glass when off. Scrolls when there are more than fit.
    GridView {
        id: grid
        x: 55; y: 236
        width: parent.width - 110; height: parent.height - y - 128
        cellWidth: width / 4; cellHeight: 104
        clip: true
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        // A count, not the list itself: when a device changes, the tiles stay put and
        // only their contents update (a new list would rebuild every tile and blink the icons).
        model: ori.devices.length
        delegate: Item {
            required property int index
            readonly property var modelData: ori.devices[index] || ({ id: "", name: "", icon: "plug", on: false, brightness: -1 })
            width: grid.cellWidth; height: grid.cellHeight
            Item {
                anchors.fill: parent; anchors.margins: 9
                scale: ma.pressed ? 0.96 : 1
                Behavior on scale { NumberAnimation { duration: 140 } }
                Glass { anchors.fill: parent; radius: 24; fill: modelData.on ? Theme.onTile : Theme.glass; shadow: modelData.on || !Theme.dark }
                Rectangle {
                    id: badge
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    width: 52; height: 52; radius: 26
                    color: modelData.on ? "#fff1d1" : (Theme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.06))
                    Icon { anchors.centerIn: parent; width: 28; height: 28; name: modelData.icon; color: modelData.on ? "#d08a0e" : Theme.muted }
                }
                Column {
                    anchors.left: badge.right; anchors.leftMargin: 12; anchors.right: parent.right; anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text {
                        width: parent.width; text: modelData.name; elide: Text.ElideRight
                        font.family: Theme.uiFont; font.pixelSize: 19; font.weight: Font.Bold
                        color: modelData.on ? Theme.onTileInk : Theme.ink
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: (modelData.on ? (modelData.brightness >= 0 ? modelData.brightness + "%" : "On") : "Off")
                              + (modelData.detail ? " · " + modelData.detail : "")
                        font.family: Theme.uiFont; font.pixelSize: 16
                        color: modelData.on ? "#5d5b66" : Theme.muted
                    }
                }
                MouseArea { id: ma; anchors.fill: parent; onClicked: ori.run("device.toggle", { id: modelData.id }) }
            }
        }
    }
    // Scroll bar: shows there's more, and where you are.
    Rectangle {
        visible: grid.contentHeight > grid.height + 4
        x: parent.width - 44; width: 5; radius: 2.5
        y: grid.y + 10 + (grid.height - 20 - height) * (grid.contentY / Math.max(1, grid.contentHeight - grid.height))
        height: Math.max(40, (grid.height - 20) * grid.height / Math.max(1, grid.contentHeight))
        color: Theme.muted; opacity: grid.moving ? 0.8 : 0.35
        Behavior on opacity { NumberAnimation { duration: 300 } }
    }

    Text {
        anchors.centerIn: grid
        visible: ori.devices.length === 0 && ori.roomsStatus !== "loading"
        text: "No devices yet.\nCheck ~/.config/ori/keys/homeassistant.env (HA_URL, HA_TOKEN)."
        horizontalAlignment: Text.AlignHCenter
        font.family: Theme.uiFont; font.pixelSize: 24; color: Theme.muted
    }

    // Brightness for all lights.
    Item {
        anchors.right: parent.right; anchors.rightMargin: 64; y: 52; width: 380; height: 58
        visible: page.lights.length > 0
        Glass { anchors.fill: parent; radius: height / 2 }
        Rectangle {
            x: 6; y: 6; height: parent.height - 12; radius: height / 2
            width: Math.max(height, (parent.width - 12) * page.avgBrightness() / 100)
            color: Theme.dark ? Qt.rgba(1, 1, 1, 0.85) : "#ffffff"
            Behavior on width { NumberAnimation { duration: 200 } }
        }
        Text { x: 24; anchors.verticalCenter: parent.verticalCenter; text: "All lights"; font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.onTileInk }
        MouseArea {
            anchors.fill: parent
            property real pending: -1
            function at(x) { return 100 * Math.max(0, Math.min(1, x / width)) }
            onReleased: function(m) { page.setAllBrightness(at(m.x)) }
        }
    }
}

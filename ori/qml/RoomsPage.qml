import QtQuick
import "."

Item {
    id: page
    property int focusIndex: 0
    readonly property var lights: ori.devices.filter(function(d) { return d.category === "dd" })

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
        anchors.right: parent.right; anchors.rightMargin: 64; y: 66
        text: ({ offline: "Offline", error: "Can't reach your smart home — retrying", loading: "Loading…",
                 not_configured: "Home Assistant isn't set up yet" })[ori.roomsStatus] || ""
        font.family: Theme.uiFont; font.pixelSize: 20; color: Theme.muted
    }

    // Scenes.
    Flickable {
        x: 64; y: 140; width: parent.width - 128; height: 80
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

    // Device tiles.
    GridView {
        id: grid
        x: 64; y: 250
        width: parent.width - 128; height: 330
        cellWidth: width / 4; cellHeight: 165
        clip: true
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
                Glass { anchors.fill: parent; radius: 26; fill: modelData.on ? Theme.onTile : Theme.glass; shadow: modelData.on || !Theme.dark }
                Icon { x: 22; y: 22; width: 34; height: 34; name: modelData.icon; color: modelData.on ? "#f5a524" : Theme.muted }
                Text {
                    x: 22; anchors.bottom: parent.bottom; anchors.bottomMargin: 46; width: parent.width - 44
                    text: modelData.name; elide: Text.ElideRight
                    font.family: Theme.uiFont; font.pixelSize: 21; font.weight: Font.Bold
                    color: modelData.on ? Theme.onTileInk : Theme.ink
                }
                Text {
                    x: 22; anchors.bottom: parent.bottom; anchors.bottomMargin: 20
                    text: modelData.on ? (modelData.brightness >= 0 ? modelData.brightness + "%" : "On") : "Off"
                    font.family: Theme.uiFont; font.pixelSize: 17
                    color: modelData.on ? "#5d5b66" : Theme.muted
                }
                MouseArea { id: ma; anchors.fill: parent; onClicked: ori.run("device.toggle", { id: modelData.id }) }
            }
        }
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
        x: 64; y: 600; width: parent.width - 128; height: 64
        visible: page.lights.length > 0
        Glass { anchors.fill: parent; radius: height / 2 }
        Rectangle {
            x: 6; y: 6; height: parent.height - 12; radius: height / 2
            width: Math.max(height, (parent.width - 12) * page.avgBrightness() / 100)
            color: Theme.dark ? Qt.rgba(1, 1, 1, 0.85) : "#ffffff"
            Behavior on width { NumberAnimation { duration: 200 } }
        }
        Text { x: 28; anchors.verticalCenter: parent.verticalCenter; text: "Brightness"; font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.onTileInk }
        MouseArea {
            anchors.fill: parent
            property real pending: -1
            function at(x) { return 100 * Math.max(0, Math.min(1, x / width)) }
            onReleased: function(m) { page.setAllBrightness(at(m.x)) }
        }
    }
}

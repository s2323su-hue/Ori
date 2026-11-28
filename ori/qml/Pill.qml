import QtQuick
import "."

// Glass button. Set `text`, `icon`, or both. `on` makes it a solid white tile.
Item {
    id: pill
    property string text: ""
    property string icon: ""
    property bool on: false
    property real fontSize: 22
    property real iconSize: 26
    property real radius: height / 2
    signal clicked()
    signal pressAndHold()
    implicitHeight: 64
    implicitWidth: row.implicitWidth + (text ? 52 : 0) + (text ? 0 : implicitHeight)

    scale: tap.pressed ? 0.95 : 1
    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

    Glass {
        anchors.fill: parent
        radius: pill.radius
        fill: pill.on ? Theme.onTile : Theme.glass
        shadow: pill.on || !Theme.dark
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 12
        Icon {
            visible: pill.icon !== ""
            name: pill.icon
            width: pill.iconSize; height: pill.iconSize
            color: pill.on ? Theme.onTileInk : Theme.ink
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            visible: pill.text !== ""
            text: pill.text
            font.family: Theme.uiFont
            font.pixelSize: pill.fontSize
            font.weight: Font.DemiBold
            color: pill.on ? Theme.onTileInk : Theme.ink
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    MouseArea {
        id: tap
        anchors.fill: parent
        anchors.margins: -8      // bigger touch target than it looks
        onClicked: pill.clicked()
        onPressAndHold: pill.pressAndHold()
    }
}

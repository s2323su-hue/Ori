import QtQuick
import "."

// App view: every page as an app icon. Open it from the dock's round button or by
// saying "show apps"; tap an icon to go there, tap outside (or press knob 1) to close.
Item {
    id: grid
    property bool open: false
    property var pages: []
    signal picked(string name)
    visible: opacity > 0.01
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

    readonly property var apps: ({
        clock:    { label: "Clock",    color: "#1c1c22", glyph: "clock" },
        music:    { label: "Music",    color: "#fa3d5f", glyph: "note" },
        lyrics:   { label: "Lyrics",   color: "#8e5cf7", glyph: "lines" },
        rooms:    { label: "Rooms",    color: "#f5a623", glyph: "bulb" },
        buses:    { label: "Buses",    color: "#2f6fe4", glyph: "bus" },
        watch:    { label: "Watch",    color: "#e8382f", glyph: "play" },
        calendar: { label: "Calendar", color: "#ffffff", glyph: "cal" },
        tasks:    { label: "Tasks",    color: "#2fa565", glyph: "check" },
        alarms:   { label: "Alarms",   color: "#ff8a1f", glyph: "alarm" },
        focus:    { label: "Focus",    color: "#3c9d5d", glyph: "tree" },
        wardrobe: { label: "Wardrobe", color: "#c4553a", glyph: "hanger" }
    })

    // dim the page behind
    Rectangle {
        anchors.fill: parent
        color: Theme.dark ? Qt.rgba(0, 0, 0, 0.55) : Qt.rgba(0.95, 0.95, 0.97, 0.55)
        MouseArea { anchors.fill: parent; onClicked: grid.open = false }
    }

    Item {
        id: sheet
        width: 1210; height: 560
        anchors.centerIn: parent
        scale: grid.open ? 1 : 0.94
        Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
        Glass { anchors.fill: parent; radius: 44 }
        MouseArea { anchors.fill: parent }        // taps on the sheet don't close it
        Text {
            x: 48; y: 34
            text: "Apps"
            font.family: Theme.uiFont; font.pixelSize: 40; font.weight: Font.Black; color: Theme.ink
        }
        Grid {
            x: 48; y: 112
            columns: 6; columnSpacing: 26; rowSpacing: 26
            Repeater {
                model: grid.pages
                delegate: Item {
                    id: app
                    required property string modelData
                    readonly property var info: grid.apps[modelData] || ({ label: modelData, color: "#888888", glyph: "clock" })
                    width: 170; height: 190
                    scale: ma.pressed ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: 120 } }
                    Rectangle {
                        id: icon
                        width: 120; height: 120; radius: 30
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: app.info.color
                        border.width: app.info.color === "#ffffff" ? 1 : 0
                        border.color: Qt.rgba(0, 0, 0, 0.08)
                        // soft top light, like an app icon
                        Rectangle {
                            anchors.fill: parent; radius: parent.radius
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.22) }
                                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.0) }
                            }
                        }
                        Canvas {
                            anchors.centerIn: parent
                            width: 64; height: 64
                            property string kind: app.info.glyph
                            property color ink: app.info.color === "#ffffff" ? "#e8382f" : "#ffffff"
                            onKindChanged: requestPaint()
                            onPaint: {
                                var g = getContext("2d"); g.reset(); g.scale(width / 24, height / 24)
                                g.strokeStyle = ink; g.fillStyle = ink
                                g.lineWidth = 2; g.lineCap = "round"; g.lineJoin = "round"
                                g.beginPath()
                                switch (kind) {
                                case "clock": g.arc(12, 12, 9, 0, Math.PI * 2); g.moveTo(12, 7); g.lineTo(12, 12); g.lineTo(15.5, 14); g.stroke(); break
                                case "note": g.moveTo(9, 18); g.lineTo(9, 5); g.lineTo(20, 3); g.lineTo(20, 16); g.stroke()
                                             g.beginPath(); g.arc(6.5, 18, 2.6, 0, Math.PI * 2); g.fill()
                                             g.beginPath(); g.arc(17.5, 16, 2.6, 0, Math.PI * 2); g.fill(); break
                                case "lines": g.moveTo(4, 6); g.lineTo(20, 6); g.moveTo(4, 12); g.lineTo(15, 12); g.moveTo(4, 18); g.lineTo(18, 18); g.stroke(); break
                                case "bulb": g.moveTo(9, 18); g.lineTo(15, 18); g.moveTo(10, 21); g.lineTo(14, 21)
                                             g.moveTo(8.5, 15); g.bezierCurveTo(4, 11.5, 6, 3, 12, 3); g.bezierCurveTo(18, 3, 20, 11.5, 15.5, 15); g.closePath(); g.stroke(); break
                                case "bus": g.rect(4, 3, 16, 15); g.moveTo(4, 11); g.lineTo(20, 11); g.moveTo(8, 18); g.lineTo(8, 21); g.moveTo(16, 18); g.lineTo(16, 21); g.stroke(); break
                                case "play": g.moveTo(8, 5); g.lineTo(19, 12); g.lineTo(8, 19); g.closePath(); g.fill(); break
                                case "cal": g.rect(3.5, 5, 17, 15); g.moveTo(3.5, 10); g.lineTo(20.5, 10); g.moveTo(8, 3); g.lineTo(8, 7); g.moveTo(16, 3); g.lineTo(16, 7); g.stroke(); break
                                case "check": g.arc(12, 12, 9, 0, Math.PI * 2); g.moveTo(8, 12.2); g.lineTo(10.8, 15); g.lineTo(16, 9.4); g.stroke(); break
                                case "alarm": g.arc(12, 13, 7.5, 0, Math.PI * 2); g.moveTo(12, 9); g.lineTo(12, 13); g.lineTo(14.5, 14.5)
                                              g.moveTo(4, 5); g.lineTo(7, 2.5); g.moveTo(20, 5); g.lineTo(17, 2.5); g.stroke(); break
                                case "tree": g.moveTo(12, 21); g.lineTo(12, 13); g.stroke()
                                             g.beginPath(); g.arc(12, 9.5, 6, 0, Math.PI * 2); g.fill(); break
                                case "hanger": g.moveTo(10, 6.5); g.bezierCurveTo(10, 4, 14, 4, 14, 6.5); g.bezierCurveTo(14, 8, 12, 8.5, 12, 10)
                                               g.lineTo(3, 17); g.lineTo(21, 17); g.lineTo(12, 10); g.stroke(); break
                                }
                            }
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: icon.bottom; anchors.topMargin: 12
                        text: app.info.label
                        font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.DemiBold; color: Theme.ink
                    }
                    MouseArea { id: ma; anchors.fill: parent; onClicked: { grid.open = false; grid.picked(app.modelData) } }
                }
            }
        }
    }
}

import QtQuick
import "."

// Clock face editor: a panel on the right while the clock shrinks to the left as a live
// preview. Opened by long-pressing the clock or "Jarvis, customise the clock".
Item {
    id: sheet
    anchors.fill: parent
    property bool open: false
    visible: opacity > 0
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 220 } }

    readonly property var cf: ori.clockFace || ({})
    function setFace(args) { ori.run("ui.clockface", args) }

    // Tap the preview side to close.
    MouseArea { anchors.fill: parent; onClicked: sheet.open = false }

    Glass {
        id: panel
        x: parent.width - width - 24 + (sheet.open ? 0 : 80); y: 24
        Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        width: 560; height: parent.height - 134       // stays above the dock
        radius: 34
        fill: Theme.wallOn ? Theme.glass : (Theme.dark ? "#1c1c21" : "#ffffff")
        MouseArea { anchors.fill: parent }    // taps on the panel stay on the panel

        Flickable {
            anchors.fill: parent; anchors.margins: 30; anchors.bottomMargin: 104
            contentHeight: col.height; clip: true
            flickableDirection: Flickable.VerticalFlick

            Column {
                id: col
                width: parent.width
                spacing: 12

                Text { text: "Clock face"; font.family: Theme.uiFont; font.pixelSize: 40; font.weight: Font.Black; color: Theme.ink }
                Item { width: 1; height: 2 }

                Text { text: "STYLE"; font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5; color: Theme.muted }
                Flow {
                    width: parent.width; spacing: 10
                    Repeater {
                        model: [{ v: "bubble", t: "Bubble" }, { v: "stack", t: "Stacked" },
                                { v: "minimal", t: "Minimal" }, { v: "analog", t: "Analogue" }]
                        Pill { required property var modelData
                            text: modelData.t; height: 56; fontSize: 19
                            on: (sheet.cf.face || "bubble") === modelData.v
                            onClicked: sheet.setFace({ face: modelData.v }) }
                    }
                }

                Text { text: "FONT"; font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5; color: Theme.muted }
                Flow {
                    width: parent.width; spacing: 10
                    Repeater {
                        model: [{ v: "Fredoka", t: "Bubbly" }, { v: "Nunito", t: "Rounded" }, { v: "Inter", t: "Clean" },
                                { v: "Anton", t: "Tall" }, { v: "Instrument Serif", t: "Elegant" }]
                        Item {
                            id: fontChip
                            required property var modelData
                            readonly property bool picked: Theme.clockFont === modelData.v
                            width: 96; height: 96
                            scale: fma.pressed ? 0.94 : 1
                            Behavior on scale { NumberAnimation { duration: 120 } }
                            Glass { anchors.fill: parent; radius: 22; fill: fontChip.picked ? Theme.onTile : Theme.glass }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter; y: 8
                                text: "12"
                                font.family: fontChip.modelData.v; font.pixelSize: 46
                                font.weight: fontChip.modelData.v === "Fredoka" ? Font.Bold
                                           : (fontChip.modelData.v === "Nunito" || fontChip.modelData.v === "Inter") ? Font.Black : Font.Normal
                                color: fontChip.picked ? Theme.onTileInk : Theme.ink
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
                                text: fontChip.modelData.t
                                font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.DemiBold
                                color: fontChip.picked ? Theme.onTileInk : Theme.muted
                            }
                            MouseArea { id: fma; anchors.fill: parent; onClicked: sheet.setFace({ font: fontChip.modelData.v }) }
                        }
                    }
                }

                Text { text: "SIZE"; font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5; color: Theme.muted }
                Row {
                    spacing: 10
                    Repeater {
                        model: [{ v: 0.8, t: "Small" }, { v: 1.0, t: "Medium" }, { v: 1.15, t: "Large" }]
                        Pill { required property var modelData
                            text: modelData.t; height: 56; fontSize: 19
                            on: Math.abs((sheet.cf.size || 1) - modelData.v) < 0.05
                            onClicked: sheet.setFace({ key: "size", value: modelData.v }) }
                    }
                }

                Text { text: "COLOUR"; font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5; color: Theme.muted }
                Row {
                    spacing: 12
                    Repeater {
                        model: Theme.paletteNames
                        Item {
                            id: sw
                            required property string modelData
                            readonly property var cols: Theme.palettes[modelData][Theme.dark ? "dark" : "light"]
                            width: 56; height: 56
                            Rectangle {
                                anchors.centerIn: parent
                                width: 62; height: 62; radius: 31
                                color: "transparent"
                                border.width: 3; border.color: Theme.ink
                                visible: ori.palette === sw.modelData
                            }
                            Rectangle {
                                anchors.fill: parent; radius: width / 2
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: sw.cols[0] }
                                    GradientStop { position: 0.5; color: sw.cols[1] }
                                    GradientStop { position: 1.0; color: sw.cols[3] }
                                }
                            }
                            MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: ori.run("ui.palette", { name: sw.modelData }) }
                        }
                    }
                    Item { width: 8; height: 1 }
                    Pill { text: "Multi"; height: 56; fontSize: 18; on: sheet.cf.colour !== "mono"
                           onClicked: sheet.setFace({ key: "colour", value: "palette" }) }
                    Pill { text: "One"; height: 56; fontSize: 18; on: sheet.cf.colour === "mono"
                           onClicked: sheet.setFace({ key: "colour", value: "mono" }) }
                }

                Text { text: "SHOW"; font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5; color: Theme.muted }
                Flow {
                    width: parent.width; spacing: 10
                    Repeater {
                        model: [{ k: "seconds", t: "Seconds" }, { k: "h24", t: "24-hour" }, { k: "date", t: "Date" },
                                { k: "weather", t: "Weather" }, { k: "widgets", t: "Widgets" }, { k: "motion", t: "Motion" }]
                        Pill { id: tp; required property var modelData
                            readonly property bool picked: sheet.cf[modelData.k] === true
                            text: modelData.t; height: 56; fontSize: 19
                            icon: tp.picked ? "check" : ""; iconSize: 18
                            on: tp.picked
                            onClicked: sheet.setFace({ key: tp.modelData.k, value: !tp.picked }) }
                    }
                }

                // ---- background: your photos (sent from your phone), soft colours, forest, album art ----
                Text { text: "BACKGROUND"; font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5; color: Theme.muted }
                Flow {
                    width: parent.width; spacing: 10
                    Repeater {
                        model: [{ v: "photo", t: "My photos" }, { v: "soft", t: "Soft colours" },
                                { v: "forest", t: "Forest" }, { v: "album", t: "Album art" }]
                        Pill { required property var modelData
                            text: modelData.t; height: 56; fontSize: 19
                            on: ori.style === "glass" && (ori.wallpaper === modelData.v
                                || (modelData.v === "photo" && ori.wallpaper === "auto" && ori.wallpaperPhoto !== "")
                                || (modelData.v === "soft" && (ori.wallpaper === "off" || (ori.wallpaper === "auto" && ori.wallpaperPhoto === ""))))
                            onClicked: ori.run("ui.wallpaper", { mode: modelData.v }) }
                    }
                    Pill { text: "None"; height: 56; fontSize: 19; on: ori.style !== "glass"
                           onClicked: ori.run("ui.style", { mode: "bubble" }) }
                }
                // Your photos: tap one to keep it, Shuffle to change every few minutes, × to remove.
                Flickable {
                    width: parent.width; height: 96
                    visible: ori.wallpaperPhotos.length > 0
                    contentWidth: photoRow.width; clip: true
                    flickableDirection: Flickable.HorizontalFlick
                    Row {
                        id: photoRow
                        spacing: 10
                        Item {
                            width: 120; height: 86
                            Rectangle {
                                anchors.fill: parent; radius: 16
                                color: ori.photoPick === "" ? Theme.onTile : Theme.glass
                                border.width: 1; border.color: Theme.line
                            }
                            Text {
                                anchors.centerIn: parent
                                text: "Shuffle"
                                font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.Bold
                                color: ori.photoPick === "" ? Theme.onTileInk : Theme.ink
                            }
                            MouseArea { anchors.fill: parent; onClicked: ori.run("ui.photo", { name: "" }) }
                        }
                        Repeater {
                            model: ori.wallpaperPhotos
                            Item {
                                id: thumb
                                required property var modelData
                                property bool confirming: false
                                width: 136; height: 86
                                Image {
                                    anchors.fill: parent; anchors.margins: 3
                                    source: thumb.modelData.url
                                    sourceSize.width: 272; sourceSize.height: 172
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }
                                Rectangle {
                                    anchors.fill: parent; radius: 14
                                    color: "transparent"
                                    border.width: ori.photoPick === thumb.modelData.name ? 4 : 1
                                    border.color: ori.photoPick === thumb.modelData.name ? Theme.accent : Theme.line
                                }
                                MouseArea { anchors.fill: parent; onClicked: ori.run("ui.photo", { name: thumb.modelData.name }) }
                                Rectangle {
                                    anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 6
                                    width: thumb.confirming ? 76 : 30; height: 30; radius: 15
                                    color: thumb.confirming ? "#ff453a" : Qt.rgba(0, 0, 0, 0.55)
                                    Text {
                                        anchors.centerIn: parent
                                        text: thumb.confirming ? "Remove" : "×"
                                        font.family: Theme.uiFont; font.pixelSize: thumb.confirming ? 14 : 20; font.weight: Font.Bold
                                        color: "#ffffff"
                                    }
                                    MouseArea {
                                        anchors.fill: parent; anchors.margins: -6
                                        onClicked: {
                                            if (thumb.confirming) ori.run("ui.photo", { name: thumb.modelData.name, action: "delete" })
                                            else { thumb.confirming = true; undoConfirm.restart() }
                                        }
                                    }
                                    Timer { id: undoConfirm; interval: 3000; onTriggered: thumb.confirming = false }
                                }
                            }
                        }
                    }
                }
                // How to add photos from a phone.
                Rectangle {
                    width: parent.width; height: addCol.height + 28; radius: 18
                    color: Theme.dark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(0, 0, 0, 0.04)
                    Column {
                        id: addCol
                        x: 18; y: 14; width: parent.width - 36
                        spacing: 4
                        Text {
                            text: ori.wallpaperPhotos.length ? "Add more from your phone" : "Add photos from your phone"
                            font.family: Theme.uiFont; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.ink
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            text: "On the same Wi-Fi, type  http://" + ((ori.shareIp || "") !== "" ? ori.shareIp + "/photos" : ori.photoAddress)
                                  + "  into your phone's browser and enter the code"
                            font.family: Theme.uiFont; font.pixelSize: 15; color: Theme.muted
                        }
                        Text {
                            text: ori.photoCode
                            font.family: Theme.clockFont; font.pixelSize: 40; font.weight: Font.Bold; font.letterSpacing: 8
                            color: Theme.accent
                        }
                    }
                }

                Text {
                    text: "NIGHT MODE  " + (ori.nightSettings.from || "23:00") + "–" + (ori.nightSettings.until || "07:00")
                    font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5; color: Theme.muted
                }
                Flow {
                    width: parent.width; spacing: 10
                    Pill { text: "Every night"; height: 56; fontSize: 19; on: ori.nightSchedule
                           onClicked: ori.run("ui.night", { mode: "schedule" }) }
                    Pill { text: "Never"; height: 56; fontSize: 19; on: !ori.nightSchedule
                           onClicked: ori.run("ui.night", { mode: "never" }) }
                    Pill { text: ori.night ? "Turn off now" : "Turn on now"; height: 56; fontSize: 19
                           icon: ori.night ? "sun" : "moon"; iconSize: 20
                           onClicked: ori.run("ui.night", { mode: ori.night ? "off" : "on" }) }
                }

                Text { text: "LOOK"; font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5; color: Theme.muted }
                Flow {
                    width: parent.width; spacing: 10
                    Repeater {
                        model: [{ v: "auto", t: "Auto" }, { v: "light", t: "Light" }, { v: "dark", t: "Dark" }]
                        Pill { required property var modelData
                            text: modelData.t; height: 56; fontSize: 19
                            on: ori.themeMode === modelData.v
                            onClicked: ori.run("ui.theme", { mode: modelData.v }) }
                    }
                    Pill { text: "Bubble"; height: 56; fontSize: 19; on: ori.style !== "glass"
                           onClicked: ori.run("ui.style", { mode: "bubble" }) }
                    Pill { text: "Liquid Glass"; height: 56; fontSize: 19; on: ori.style === "glass"
                           onClicked: ori.run("ui.style", { mode: "glass" }) }
                }
                Item { width: 1; height: 10 }
            }
        }

        Pill {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 26
            width: parent.width - 60; height: 64
            text: "Done"; on: true
            onClicked: sheet.open = false
        }
    }
}

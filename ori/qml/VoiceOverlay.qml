import QtQuick
import "."

// A glass capsule at the bottom while Ori listens, thinks or talks.
Item {
    id: root
    readonly property string state_: ori.voice.state || "idle"
    readonly property bool shown: state_ !== "idle"
    z: 60

    // Keep the last reply readable for a moment after Ori stops talking.
    property string heard: ""
    property string reply: ""
    Connections {
        target: ori
        function onVoiceChanged() {
            if (ori.voice.heard !== undefined) root.heard = ori.voice.heard
            if (ori.voice.reply !== undefined) root.reply = ori.voice.reply
            if (ori.voice.state === "listening") { root.heard = ""; root.reply = "" }
        }
    }

    Item {
        id: capsule
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 120, Math.max(360, words.implicitWidth + 170))
        height: 108
        y: root.shown ? parent.height - height - 110 : parent.height + 20
        opacity: root.shown ? 1 : 0
        Behavior on y { NumberAnimation { duration: 460; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
        Behavior on opacity { NumberAnimation { duration: 260 } }
        Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

        Glass { anchors.fill: parent; radius: height / 2; fill: Theme.dark ? Qt.rgba(0.12, 0.12, 0.14, 0.92) : Qt.rgba(1, 1, 1, 0.92) }

        // Orb: breathes when listening, orbits when thinking, bounces when speaking.
        Item {
            id: orb
            x: 22; anchors.verticalCenter: parent.verticalCenter
            width: 68; height: 68
            Rectangle {
                anchors.centerIn: parent
                width: 58; height: 58; radius: 29
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.lyricAccents[1] }
                    GradientStop { position: 1; color: Theme.lyricAccents[2] }
                }
                SequentialAnimation on scale {
                    running: root.state_ === "listening"; loops: Animation.Infinite
                    NumberAnimation { to: 1.12; duration: 700; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.92; duration: 700; easing.type: Easing.InOutSine }
                }
                RotationAnimation on rotation { running: root.state_ === "thinking"; loops: Animation.Infinite; from: 0; to: 360; duration: 1100 }
            }
            Row {
                anchors.centerIn: parent
                spacing: 5
                visible: root.state_ === "speaking"
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        width: 6; radius: 3; color: "#ffffff"
                        anchors.verticalCenter: parent.verticalCenter
                        height: 12
                        SequentialAnimation on height {
                            running: root.state_ === "speaking"; loops: Animation.Infinite
                            PauseAnimation { duration: index * 90 }
                            NumberAnimation { to: 30; duration: 220; easing.type: Easing.OutQuad }
                            NumberAnimation { to: 10; duration: 260; easing.type: Easing.InQuad }
                        }
                    }
                }
            }
        }

        Column {
            id: words
            x: 112; anchors.verticalCenter: parent.verticalCenter
            width: capsule.width - 140
            spacing: 4
            Text {
                width: parent.width; elide: Text.ElideRight
                text: root.reply || root.heard || ({ listening: "Listening…", thinking: "Thinking…", speaking: "" })[root.state_] || ""
                font.family: Theme.uiFont; font.pixelSize: 26; font.weight: Font.Bold; color: Theme.ink
                maximumLineCount: 2; wrapMode: Text.WordWrap
            }
            Text {
                width: parent.width; elide: Text.ElideRight
                visible: root.reply !== "" && root.heard !== ""
                text: "“" + root.heard + "”"
                font.family: Theme.serifFont; font.italic: true; font.pixelSize: 20; color: Theme.muted
            }
        }
        MouseArea { anchors.fill: parent; onClicked: ori.run("voice.cancel", {}) }
    }
}

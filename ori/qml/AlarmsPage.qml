import QtQuick
import "."
import QtQuick.Controls

// Alarms on the left (tap one to edit, switch to turn on/off, New to add);
// timers on the right with quick-start buttons.
Item {
    id: page
    property date now: new Date()
    Timer { interval: 1000; running: page.visible; repeat: true; onTriggered: page.now = new Date() }

    // knob 2: turn = scroll alarms, press = new alarm
    function knob(kind, dir) {
        if (kind === "turn") alarmList.flick(0, -dir * 900)
        else if (kind === "press") editor.openNew()
    }

    // ------- alarms (left) -------
    Item {
        x: 64; y: 44; width: 690; height: parent.height - y - 120

        Row {
            id: alarmHeader
            width: parent.width
            Text { text: "Alarms"; font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink; width: parent.width - 150 }
            Pill { icon: "plus"; text: "New"; height: 60; fontSize: 20; iconSize: 22; onClicked: editor.openNew() }
        }

        ListView {
            id: alarmList
            anchors.top: alarmHeader.bottom; anchors.topMargin: 18
            width: parent.width; anchors.bottom: parent.bottom
            clip: true; spacing: 12
            model: ori.alarms
            delegate: Item {
                required property var modelData
                width: alarmList.width; height: 104
                Glass { anchors.fill: parent; radius: 22 }
                Text {
                    x: 22; y: 10
                    text: modelData.time
                    font.family: Theme.clockFont; font.pixelSize: 56; font.weight: Font.Black
                    color: modelData.enabled ? Theme.ink : Theme.muted
                }
                Text {
                    x: 24; y: 72
                    text: modelData.repeat + (modelData.label ? " · " + modelData.label : "")
                          + (modelData.music ? " · ♪ " + (modelData.music === "liked" ? "Liked songs" : modelData.music) : "")
                    font.family: Theme.uiFont; font.pixelSize: 16; color: Theme.muted
                }
                // Switch.
                Rectangle {
                    anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter
                    width: 72; height: 42; radius: 21
                    color: modelData.enabled ? Theme.accent : Theme.track
                    Behavior on color { ColorAnimation { duration: 200 } }
                    Rectangle {
                        width: 34; height: 34; radius: 17; y: 4; color: "#ffffff"
                        x: modelData.enabled ? parent.width - width - 4 : 4
                        Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
                    }
                    MouseArea { anchors.fill: parent; anchors.margins: -10; onClicked: ori.run("alarm.toggle", { id: modelData.id }) }
                }
                MouseArea { anchors.fill: parent; anchors.rightMargin: 110; onClicked: editor.openEdit(modelData) }
            }
        }
        Text {
            anchors.top: alarmList.top; anchors.topMargin: 30
            visible: ori.alarms.length === 0
            text: "No alarms"
            font.family: Theme.uiFont; font.pixelSize: 22; color: Theme.muted
        }

    }

    // ------- timers (right) -------
    Item {
        x: 800; y: 44; width: parent.width - x - 64; height: parent.height - y - 120
        Column {
            width: parent.width; spacing: 12
            Text { text: "Timers"; font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink }
            Item { width: 1; height: 8 }
            Repeater {
                model: ori.timers
                delegate: Item {
                    required property var modelData
                    width: parent.width; height: 84
                    Glass { anchors.fill: parent; radius: 22 }
                    // progress along the bottom
                    Rectangle {
                        x: 16; anchors.bottom: parent.bottom; anchors.bottomMargin: 10; height: 4; radius: 2
                        width: (parent.width - 32) * Math.max(0, Math.min(1, (modelData.ends - page.now.getTime() / 1000) / modelData.total))
                        color: Theme.accent
                    }
                    Text {
                        x: 20; anchors.verticalCenter: parent.verticalCenter
                        property int remaining: Math.max(0, Math.round(modelData.ends - page.now.getTime() / 1000))
                        text: Math.floor(remaining / 60) + ":" + ("0" + remaining % 60).slice(-2) + "   " + modelData.label
                        font.family: Theme.uiFont; font.pixelSize: 28; font.weight: Font.Bold; color: Theme.ink
                    }
                    Pill { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        icon: "close"; width: 44; height: 44; iconSize: 18; onClicked: ori.run("timer.cancel", { id: modelData.id }) }
                }
            }
            Item { width: 1; height: 8 }
            Text { text: "Quick timer"; font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.muted }
            Grid {
                columns: 3; spacing: 12
                Repeater {
                    model: [1, 3, 5, 10, 15, 30]
                    Pill { required property int modelData; text: modelData + " min"; width: 128; height: 64; fontSize: 20
                        onClicked: ori.run("timer.start", { seconds: modelData * 60 }) }
                }
            }
        }
    }


    // ------- alarm editor sheet -------
    Item {
        id: editor
        anchors.fill: parent
        visible: opacity > 0
        opacity: open ? 1 : 0
        property bool open: false
        property string editId: ""
        property var days: []
        property string music: ""          // "" = chime, "liked", or a playlist / mood
        readonly property var wakeChoices: {
            var list = [{ label: "Chime", value: "" }, { label: "Liked songs", value: "liked" },
                        { label: "Gentle", value: "gentle morning" }, { label: "Upbeat", value: "upbeat morning" }]
            var known = false
            for (var i = 0; i < list.length; i++) if (list[i].value === music) known = true
            if (!known) list.push({ label: music, value: music })     // set by voice, e.g. "my morning playlist"
            return list
        }
        z: 10
        Behavior on opacity { NumberAnimation { duration: 220 } }

        function openNew() { editId = ""; hours.currentIndex = 7; minutes.currentIndex = 0; days = []; music = ""; open = true }
        function openEdit(a) {
            editId = a.id
            hours.currentIndex = parseInt(a.time.split(":")[0])
            minutes.currentIndex = parseInt(a.time.split(":")[1])
            days = a.days.slice(0); music = a.music || ""; open = true
        }
        function toggleDay(d) {
            var copy = days.slice(0), i = copy.indexOf(d)
            if (i >= 0) copy.splice(i, 1); else copy.push(d)
            days = copy
        }
        function save() {
            var t = ("0" + hours.currentIndex).slice(-2) + ":" + ("0" + minutes.currentIndex).slice(-2)
            if (editId) ori.run("alarm.update", { id: editId, time: t, days: days, music: music })
            else ori.run("alarm.add", { time: t, days: days, music: music })
            open = false
        }

        Rectangle { anchors.fill: parent; color: Theme.dark ? Qt.rgba(0, 0, 0, 0.55) : Qt.rgba(0.95, 0.94, 0.92, 0.6) }
        MouseArea { anchors.fill: parent; onClicked: editor.open = false }

        Glass {
            anchors.centerIn: parent
            width: 760; height: 690
            fill: Theme.dark ? "#1c1c21" : "#ffffff"
            scale: editor.open ? 1 : 0.94
            Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }
            MouseArea { anchors.fill: parent }   // swallow taps

            Row {
                anchors.horizontalCenter: parent.horizontalCenter; y: 40
                spacing: 20
                Tumbler { id: hours; model: 24; visibleItemCount: 3; width: 200; height: 300; delegate: wheelDigit }
                Text { text: ":"; font.family: Theme.clockFont; font.pixelSize: 110; font.weight: Font.Black; color: Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                Tumbler { id: minutes; model: 60; visibleItemCount: 3; width: 200; height: 300; delegate: wheelDigit }
            }
            Component {
                id: wheelDigit
                Text {
                    required property int index
                    required property int modelData
                    text: ("0" + modelData).slice(-2)
                    font.family: Theme.clockFont; font.pixelSize: 100; font.weight: Font.Black
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    color: Theme.ink
                    opacity: 1.0 - Math.abs(Tumbler.displacement) / 1.6
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; y: 360
                spacing: 10
                Repeater {
                    model: ["M", "T", "W", "T", "F", "S", "S"]
                    Pill { required property int index; required property string modelData
                        text: modelData; width: 76; height: 64; fontSize: 22
                        on: editor.days.indexOf(index) >= 0
                        onClicked: editor.toggleDay(index) }
                }
            }
            // What wakes you: the chime, or music that fades in from quiet.
            Text {
                x: 52; y: 448
                text: "WAKE WITH"
                font.family: Theme.uiFont; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 1.5
                color: Theme.muted
            }
            Flickable {
                x: 40; y: 474; width: parent.width - 80; height: 64
                contentWidth: wakeRow.width; clip: true
                flickableDirection: Flickable.HorizontalFlick
                Row {
                    id: wakeRow
                    spacing: 10
                    Repeater {
                        model: editor.wakeChoices
                        Pill { required property var modelData
                            text: modelData.label; height: 56; fontSize: 19
                            icon: modelData.value === "" ? "alarm" : "note"; iconSize: 20
                            on: editor.music === modelData.value
                            onClicked: editor.music = modelData.value }
                    }
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 30
                spacing: 16
                Pill { text: "Delete"; height: 64; visible: editor.editId !== ""; onClicked: { ori.run("alarm.remove", { id: editor.editId }); editor.open = false } }
                Pill { text: "Cancel"; height: 64; onClicked: editor.open = false }
                Pill { text: "Save"; height: 64; on: true; onClicked: editor.save() }
            }
        }
    }
}

import QtQuick
import "."
import QtQuick.Controls

// Calendar on the left, alarms and timers on the right.
Item {
    id: page
    property date now: new Date()
    Timer { interval: 1000; running: page.visible; repeat: true; onTriggered: page.now = new Date() }

    function knob(kind, dir) {
        if (kind === "turn") agenda.flick(0, -dir * 900)
        else if (kind === "press") ori.run("calendar.refresh", {})
    }
    // Today + the next 2 days (the service now fetches whole months for the Calendar page).
    readonly property var upcoming: {
        var t = new Date(page.now.getFullYear(), page.now.getMonth(), page.now.getDate())
        function iso(d) { return d.getFullYear() + "-" + ("0" + (d.getMonth() + 1)).slice(-2) + "-" + ("0" + d.getDate()).slice(-2) }
        var today = iso(t), limit = iso(new Date(t.getFullYear(), t.getMonth(), t.getDate() + 2))
        var out = []
        for (var i = 0; i < ori.events.length; i++) {
            var e = ori.events[i], last = e.end || e.date
            if (last >= today && e.date <= limit)
                out.push(Object.assign({}, e, { date: e.date < today ? today : e.date }))
        }
        out.sort(function(a, b) { return (a.date + (a.time || "")) < (b.date + (b.time || "")) ? -1 : 1 })
        return out
    }
    function dayLabel(iso) {
        var d = new Date(iso + "T00:00:00")
        var t = new Date(); t.setHours(0, 0, 0, 0)
        var diff = Math.round((d - t) / 86400000)
        return diff === 0 ? "Today" : diff === 1 ? "Tomorrow" : Qt.formatDate(d, "dddd")
    }

    Text {
        x: 64; y: 44
        text: Qt.formatDate(page.now, "dddd")
        font.family: Theme.uiFont; font.pixelSize: 54; font.weight: Font.Black; color: Theme.ink
    }
    Text {
        x: 66; y: 112
        text: Qt.formatDate(page.now, "d MMMM")
        font.family: Theme.serifFont; font.italic: true; font.pixelSize: 34; color: Theme.accent
    }

    // ------- agenda -------
    ListView {
        id: agenda
        x: 64; y: 180; width: 660; height: parent.height - y - 120
        clip: true
        spacing: 12
        model: page.upcoming
        delegate: Item {
            required property var modelData
            required property int index
            readonly property bool firstOfDay: index === 0 || page.upcoming[index - 1].date !== modelData.date
            width: agenda.width; height: card.height + (firstOfDay ? 44 : 0)
            Text {
                visible: parent.firstOfDay
                y: 10
                text: page.dayLabel(modelData.date)
                font.family: Theme.uiFont; font.pixelSize: 20; font.weight: Font.Bold; font.letterSpacing: 1
                color: Theme.muted
            }
            Item {
            id: card
            width: parent.width; height: 86
            anchors.bottom: parent.bottom
            Glass { anchors.fill: parent; radius: 22 }
            Rectangle { x: 18; y: 18; width: 6; height: parent.height - 36; radius: 3; color: Theme.accent }
            Text {
                x: 42; y: 16; width: parent.width - 200
                text: modelData.title; elide: Text.ElideRight
                font.family: Theme.uiFont; font.pixelSize: 24; font.weight: Font.Bold; color: Theme.ink
            }
            Text {
                x: 42; y: 50; width: parent.width - 200
                text: modelData.location; elide: Text.ElideRight; visible: text !== ""
                font.family: Theme.uiFont; font.pixelSize: 17; color: Theme.muted
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: 22; anchors.verticalCenter: parent.verticalCenter
                text: modelData.time ? modelData.time + (modelData.until ? "\n" + modelData.until : "") : "All day"
                horizontalAlignment: Text.AlignRight
                font.family: Theme.uiFont; font.pixelSize: 19; font.weight: Font.DemiBold; color: Theme.muted
            }
            }
        }
    }
    Column {
        anchors.centerIn: agenda
        spacing: 12
        visible: page.upcoming.length === 0
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: ({ needs_signin: "Calendar needs you to sign in again", offline: "Offline", error: "Couldn't load your calendar", loading: "Loading…" })[ori.calendarStatus] || "Nothing planned"
            font.family: Theme.uiFont; font.pixelSize: 26; font.weight: Font.Bold; color: Theme.ink
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: ori.calendarStatus === "needs_signin"
            text: "On the Pi, run:  ori-google-signin"
            font.family: "monospace"; font.pixelSize: 19; color: Theme.muted
        }
    }

    // ------- alarms + timers -------
    Item {
        x: 770; y: 44; width: parent.width - x - 64; height: parent.height - y - 120

        Row {
            id: alarmHeader
            width: parent.width
            Text { text: "Alarms"; font.family: Theme.uiFont; font.pixelSize: 34; font.weight: Font.Black; color: Theme.ink; width: parent.width - 64 }
            Pill { icon: "plus"; width: 56; height: 56; iconSize: 24; onClicked: editor.openNew() }
        }

        ListView {
            id: alarmList
            anchors.top: alarmHeader.bottom; anchors.topMargin: 18
            width: parent.width; height: 360
            clip: true; spacing: 10
            model: ori.alarms
            delegate: Item {
                required property var modelData
                width: alarmList.width; height: 92
                Glass { anchors.fill: parent; radius: 22 }
                Text {
                    x: 22; y: 10
                    text: modelData.time
                    font.family: Theme.clockFont; font.pixelSize: 48; font.weight: Font.Black
                    color: modelData.enabled ? Theme.ink : Theme.muted
                }
                Text {
                    x: 24; y: 62
                    text: modelData.repeat + (modelData.label ? " · " + modelData.label : "")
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

        // Timers.
        Column {
            anchors.top: alarmList.bottom; anchors.topMargin: 20
            width: parent.width; spacing: 10
            Text { text: "Timers"; font.family: Theme.uiFont; font.pixelSize: 28; font.weight: Font.Black; color: Theme.ink }
            Repeater {
                model: ori.timers
                delegate: Item {
                    required property var modelData
                    width: parent.width; height: 64
                    Glass { anchors.fill: parent; radius: 20 }
                    Text {
                        x: 20; anchors.verticalCenter: parent.verticalCenter
                        property int remaining: Math.max(0, Math.round(modelData.ends - page.now.getTime() / 1000))
                        text: Math.floor(remaining / 60) + ":" + ("0" + remaining % 60).slice(-2) + "   " + modelData.label
                        font.family: Theme.uiFont; font.pixelSize: 22; font.weight: Font.Bold; color: Theme.ink
                    }
                    Pill { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        icon: "close"; width: 44; height: 44; iconSize: 18; onClicked: ori.run("timer.cancel", { id: modelData.id }) }
                }
            }
            Row {
                spacing: 10
                visible: ori.timers.length === 0
                Repeater {
                    model: [1, 5, 10, 25]
                    Pill { required property int modelData; text: modelData + " min"; height: 52; fontSize: 18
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
        z: 10
        Behavior on opacity { NumberAnimation { duration: 220 } }

        function openNew() { editId = ""; hours.currentIndex = 7; minutes.currentIndex = 0; days = []; open = true }
        function openEdit(a) {
            editId = a.id
            hours.currentIndex = parseInt(a.time.split(":")[0])
            minutes.currentIndex = parseInt(a.time.split(":")[1])
            days = a.days.slice(0); open = true
        }
        function toggleDay(d) {
            var copy = days.slice(0), i = copy.indexOf(d)
            if (i >= 0) copy.splice(i, 1); else copy.push(d)
            days = copy
        }
        function save() {
            var t = ("0" + hours.currentIndex).slice(-2) + ":" + ("0" + minutes.currentIndex).slice(-2)
            if (editId) ori.run("alarm.update", { id: editId, time: t, days: days })
            else ori.run("alarm.add", { time: t, days: days })
            open = false
        }

        Rectangle { anchors.fill: parent; color: Theme.dark ? Qt.rgba(0, 0, 0, 0.55) : Qt.rgba(0.95, 0.94, 0.92, 0.6) }
        MouseArea { anchors.fill: parent; onClicked: editor.open = false }

        Glass {
            anchors.centerIn: parent
            width: 760; height: 600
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
                anchors.horizontalCenter: parent.horizontalCenter; y: 370
                spacing: 10
                Repeater {
                    model: ["M", "T", "W", "T", "F", "S", "S"]
                    Pill { required property int index; required property string modelData
                        text: modelData; width: 76; height: 64; fontSize: 22
                        on: editor.days.indexOf(index) >= 0
                        onClicked: editor.toggleDay(index) }
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 36
                spacing: 16
                Pill { text: "Delete"; height: 64; visible: editor.editId !== ""; onClicked: { ori.run("alarm.remove", { id: editor.editId }); editor.open = false } }
                Pill { text: "Cancel"; height: 64; onClicked: editor.open = false }
                Pill { text: "Save"; height: 64; on: true; onClicked: editor.save() }
            }
        }
    }
}

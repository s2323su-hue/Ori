import QtQuick
import "."

// Style "flow": the whole song scrolls past. The current line is big and gets a
// colour sweep timed to the line; lines around it fade out with distance.
Item {
    id: flowStyle
    property var page: null
    readonly property int index: page ? page.index : -1
    readonly property color sweep: Theme.lyricAccents[(Math.max(0, index) >> 2) % Theme.lyricAccents.length]

    function reset() { list.positionViewAtBeginning() }

    ListView {
        id: list
        anchors.fill: parent
        anchors.leftMargin: 90; anchors.rightMargin: 90
        model: flowStyle.page ? flowStyle.page.lines : []
        currentIndex: Math.max(0, flowStyle.index)
        interactive: false
        spacing: 22
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: height * 0.36
        preferredHighlightEnd: height * 0.36 + 120
        highlightMoveDuration: 650
        highlightMoveVelocity: -1
        cacheBuffer: 2000

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property int dist: Math.abs(index - flowStyle.index)
            readonly property bool isCurrent: index === flowStyle.index
            readonly property bool empty: modelData.text === ""
            width: list.width
            height: label.implicitHeight
            opacity: flowStyle.index < 0 ? (index < 4 ? 0.5 : 0.25) : (dist === 0 ? 1 : dist === 1 ? 0.42 : dist === 2 ? 0.22 : 0.12)
            Behavior on opacity { NumberAnimation { duration: 450 } }

            Text {
                id: label
                width: parent.width
                text: row.empty ? "•  •  •" : row.modelData.text
                wrapMode: Text.WordWrap
                font.family: Theme.uiFont
                font.pixelSize: 64
                font.weight: Font.Black
                font.letterSpacing: -1.5
                color: Theme.ink
                lineHeight: 0.95
                transformOrigin: Item.Left
                scale: row.isCurrent ? 1.0 : 0.82
                Behavior on scale { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
            }

            // Karaoke sweep: a coloured copy revealed left to right over the line.
            Item {
                id: sweepClip
                visible: row.isCurrent && !row.empty
                height: label.height
                width: 0
                clip: true
                Text {
                    width: label.width
                    text: label.text
                    wrapMode: Text.WordWrap
                    font: label.font
                    lineHeight: 0.95
                    color: flowStyle.sweep
                    transformOrigin: Item.Left
                    scale: label.scale
                }
            }
            onIsCurrentChanged: {
                sweepAnim.stop()
                sweepClip.width = 0
                if (isCurrent && flowStyle.page) {
                    sweepAnim.duration = Math.min(flowStyle.page.lineMs * 0.9, 6000)
                    sweepAnim.start()
                }
            }
            NumberAnimation { id: sweepAnim; target: sweepClip; property: "width"; from: 0; to: label.contentWidth + 10; easing.type: Easing.InOutSine }
        }
    }
}

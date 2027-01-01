import QtQuick
import App

Item {
    id: line
    property string text: ""
    property int size: 34
    property int from: 0
    property real most: 600
    property int rows: 2
    // fly(index) says how far that word has come, 1 when it stands
    property var fly: () => 1
    property bool falls: false
    property int gapX: 5
    property int gapY: 4
    readonly property bool whole: text.length > 26
    readonly property var words: whole ? [text] : text.match(/[^\s，。：！？、）】]+[，。：！？、）】]*/g) ?? []
    onWordsChanged: Qt.callLater(place)
    onMostChanged: Qt.callLater(place)
    Accessible.role: Accessible.Heading
    Accessible.name: text

    function place() {
        const gapX = Ui.sp(line.gapX), gapY = Ui.sp(line.gapY)
        let row = [], x = 0, y = 0, wide = 0
        const end = () => {
            const high = Math.max(0, ...row.map(one => one.height + (one.low ? one.words.font.pixelSize * 0.18 : 0)))
            for (const one of row) one.y = y + high - one.height - (one.low ? one.words.font.pixelSize * 0.18 : 0)
            wide = Math.max(wide, x - gapX)
            y += high + gapY
            row = []
            x = 0
        }
        for (let i = 0; i < papers.count; ++i) {
            const one = papers.itemAt(i)
            if (!one) return
            if (row.length > 0 && x + one.width > line.most) end()
            one.x = x
            x += one.width + gapX
            row.push(one)
        }
        if (row.length > 0) end()
        implicitWidth = wide
        implicitHeight = Math.max(0, y - gapY)
    }

    Repeater {
        id: papers
        model: line.words
        // placed the moment the last paper is there, or a fast change shows them stacked
        onItemAdded: (index, item) => { if (index === count - 1) line.place() }
        delegate: Item {
            id: paper
            required property int index
            required property string modelData
            readonly property alias words: words
            readonly property int kind: (index + line.from) % 4
            readonly property bool low: index > 0 && modelData.length < 4 && /^[A-Za-z'’]+$/.test(modelData)
            readonly property real em: words.font.pixelSize
            function at(x, y, inset) { return Qt.point(x * (width - 2 * inset) + inset, y * (height - 2 * inset) + inset) }
            readonly property var cut: [[0, 0.07, 0.99, 0, 1, 0.95, 0.015, 1], [0.015, 0, 1, 0.06, 0.985, 1, 0, 0.96],
                                        [0, 0.03, 0.98, 0, 1, 1, 0.01, 0.94], [0.01, 0.05, 1, 0, 0.99, 0.94, 0, 1]][kind]
            width: words.width + em * 0.8
            height: words.height + em * 0.3
            rotation: (line.whole ? 0 : [-1.3, 1, -0.7, 1.4][kind]) + (line.falls ? 9 * (1 - come) : 0)
            onWidthChanged: Qt.callLater(line.place)
            onHeightChanged: Qt.callLater(line.place)
            readonly property real come: line.fly(index)
            opacity: come
            transform: Translate { x: line.falls ? 0 : -Ui.sp(60) * (1 - paper.come); y: (!line.whole && paper.kind === 1 ? -Ui.sp(2) : 0) - (line.falls ? Ui.sp(26) * (1 - paper.come) : 0) }
            MangaCut {
                anchors.fill: parent
                a: paper.at(paper.cut[0], paper.cut[1], 0)
                b: paper.at(paper.cut[2], paper.cut[3], 0)
                c: paper.at(paper.cut[4], paper.cut[5], 0)
                d: paper.at(paper.cut[6], paper.cut[7], 0)
                rim: Ui.sp(5) / 2
                edge: Theme.night ? "#fffdf8" : "#1b1718"
                fill: ["#1b1718", Theme.pal.chosen, "#fffdf8", "#e60012"][paper.kind]
            }
            Text {
                id: words
                anchors { centerIn: parent; verticalCenterOffset: -paper.em * 0.02 }
                width: Math.min(implicitWidth, fit)
                readonly property real em: font.pixelSize
                readonly property real room: line.most - em * 0.8
                property real fit: room
                readonly property var asked: [text, font, room, maximumLineCount]
                onAskedChanged: fit = maximumLineCount > 1 ? Ui.balanced(words, room) : room
                text: paper.modelData
                color: paper.kind === 0 || paper.kind === 3 ? "#ffffff" : "#1b1718"
                readonly property real share: line.whole ? 0.7 : paper.low ? 0.68 : 1
                font.pixelSize: Ui.tp(line.size * share)
                font.letterSpacing: 0.3
                maximumLineCount: line.words.length === 1 ? line.rows : 1
                // a Text that may wrap takes an elided first line for its whole width, and keeps it
                wrapMode: maximumLineCount > 1 ? Text.Wrap : Text.NoWrap
                elide: Text.ElideRight
            }
        }
    }
}

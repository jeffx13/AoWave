pragma ComponentBehavior: Bound
import QtQuick

// the Boss key's cover, a formula sheet that scales to the window, then scrolls when small
Rectangle {
    id: sheet

    // whether the app keeps a key; the sheet takes every other one while it has focus
    property var passes: event => false
    property int tab: 0
    property real fit: 1
    // names only, to test yourself; what the pointer is on still shows
    property bool hidden: false
    signal hideRequested()
    signal moveRequested()

    readonly property var tabs: CheatSheetData.tabs
    // the page is laid out once in these units, then scaled to the window
    readonly property int column: 540
    readonly property int nameColumn: 136
    readonly property int columnGap: 44
    readonly property int blockGap: 20
    readonly property int margin: 36
    readonly property real minScale: 0.78
    readonly property real maxScale: 1.35
    readonly property int headerSize: 19
    readonly property int tabSize: 15

    color: Theme.sheetPaper
    focus: true
    onTabChanged: view.contentY = 0

    Keys.onShortcutOverride: event => event.accepted = !sheet.passes(event)
    Keys.onPressed: event => {
        const count = sheet.tabs.length
        const digit = event.key - Qt.Key_1
        const jump = {
            [Qt.Key_Down]: 60, [Qt.Key_Up]: -60, [Qt.Key_Space]: view.height * 0.9, [Qt.Key_PageDown]: view.height * 0.9,
            [Qt.Key_PageUp]: -view.height * 0.9, [Qt.Key_Home]: -view.contentHeight, [Qt.Key_End]: view.contentHeight
        }[event.key]
        if (event.key === Qt.Key_Right) sheet.tab = (sheet.tab + 1) % count
        else if (event.key === Qt.Key_Left) sheet.tab = (sheet.tab + count - 1) % count
        else if (digit >= 0 && digit < count) sheet.tab = digit
        else if (event.key === Qt.Key_H) sheet.hidden = !sheet.hidden
        else if (jump) view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, view.contentY + jump))
        else if (event.key === Qt.Key_Escape) sheet.hideRequested()
        event.accepted = true
    }

    // shares blocks in order between columns starting at these heights, tallest end minimised
    function split(heights, starts) {
        const end = list => list.reduce((y, h) => y + h + blockGap, starts[0]) - (list.length ? blockGap : 0)
        if (starts.length === 1) return { counts: [heights.length], tallest: end(heights) }
        let best = null
        for (let i = 0; i <= heights.length; ++i) {
            const rest = split(heights.slice(i), starts.slice(1))
            const tallest = Math.max(end(heights.slice(0, i)), rest.tallest)
            if (!best || tallest < best.tallest) best = { counts: [i].concat(rest.counts), tallest }
        }
        return best
    }

    function relayout() {
        const all = []
        for (let i = 0; i < blocks.count; ++i) {
            const block = blocks.itemAt(i) as Block
            if (block) all.push(block)
        }
        if (!all.length || view.width <= 0) return
        const wide = all.filter(b => b.wide)
        const flow = all.filter(b => !b.wide)
        const wideWidth = wide.reduce((w, b) => Math.max(w, b.width), 0)
        const wideHeight = wide.reduce((h, b) => h + b.height + blockGap, 0)
        const heights = flow.map(b => b.height)
        const across = Math.ceil((wideWidth + columnGap) / (column + columnGap))
        const sizeFor = n => {
            const starts = Array.from({ length: n }, (_, c) => c < across ? wideHeight : 0)
            const parts = split(heights, starts)
            return { parts, starts, width: Math.max(wideWidth, n * column + (n - 1) * columnGap) + 2 * margin,
                     height: Math.max(wideHeight, parts.tallest) + 2 * margin }
        }
        const scaleOf = size => Math.min(maxScale, view.width / size.width, view.height / size.height)
        let best = sizeFor(3)
        for (const n of [2, 1]) {
            const size = sizeFor(n)
            if (scaleOf(size) > scaleOf(best) * 1.02) best = size
        }
        if (scaleOf(best) < minScale)
            best = [3, 2, 1].map(sizeFor).find(size => size.width * minScale <= view.width) ?? sizeFor(1)
        fit = Math.max(minScale, scaleOf(best))

        let y = margin
        for (const b of wide) {
            b.x = margin
            b.y = y
            y += b.height + blockGap
        }
        let next = 0
        best.parts.counts.forEach((count, c) => {
            let top = margin + best.starts[c]
            for (let k = 0; k < count; ++k) {
                const b = flow[next++]
                b.x = margin + c * (column + columnGap)
                b.y = top
                top += b.height + blockGap
            }
        })
        page.width = best.width
        page.height = best.height
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
    }

    Item {
        id: header
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 54

        // the title bar is covered, so the window moves from here
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onPressed: sheet.moveRequested()
        }
        Text {
            anchors { left: parent.left; leftMargin: 28; verticalCenter: parent.verticalCenter }
            text: "Quantitative methods: formula sheet"
            color: Theme.sheetInk
            font.family: Theme.serifFamily
            font.pixelSize: sheet.headerSize
            font.weight: Font.DemiBold
        }
        Row {
            anchors { right: parent.right; rightMargin: 28; verticalCenter: parent.verticalCenter }
            spacing: 24
            Repeater {
                model: sheet.tabs
                delegate: Text {
                    id: tabLabel
                    required property var modelData
                    required property int index
                    text: (index + 1) + "  " + modelData.title
                    color: index === sheet.tab ? Theme.sheetAccent : Theme.sheetMuted
                    font.family: Theme.serifFamily
                    font.pixelSize: sheet.tabSize
                    Rectangle {
                        anchors { top: parent.bottom; topMargin: 4 }
                        width: parent.width
                        height: 2
                        color: Theme.sheetAccent
                        visible: tabLabel.index === sheet.tab
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: sheet.tab = tabLabel.index
                    }
                }
            }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.sheetRule }
    }

    Flickable {
        id: view
        anchors { left: parent.left; right: parent.right; top: header.bottom; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: Math.max(width, page.width * sheet.fit)
        contentHeight: Math.max(height, page.height * sheet.fit)
        onWidthChanged: Qt.callLater(sheet.relayout)
        onHeightChanged: Qt.callLater(sheet.relayout)

        Item {
            id: page
            x: Math.max(0, (view.width - width * sheet.fit) / 2)
            scale: sheet.fit
            transformOrigin: Item.TopLeft

            Repeater {
                id: blocks
                model: sheet.tabs[sheet.tab].blocks
                delegate: Block {
                    columnWidth: sheet.column
                    onWidthChanged: Qt.callLater(sheet.relayout)
                    onHeightChanged: Qt.callLater(sheet.relayout)
                }
            }
        }
    }

    component Block: Column {
        id: block
        required property var modelData
        property real columnWidth
        readonly property bool wide: !!modelData.wide
        // the formula column that makes the block shortest; a wider formula puts its note underneath
        readonly property real mathColumn: {
            const rows = []
            for (let i = 0; i < entries.count; ++i) {
                const entry = entries.itemAt(i) as Entry
                if (entry) rows.push({ width: entry.mathWidth, height: entry.mathHeight, note: noteMetrics.advanceWidth(entry.noteText) })
            }
            const room = width - sheet.nameColumn
            const lines = (note, across) => note > 0 ? Math.ceil(note * 1.1 / across) * noteMetrics.height : 0
            let best = 0
            let shortest = Infinity
            for (const cap of rows.map(row => row.width)) {
                if (cap > room - 130) continue
                const height = rows.reduce((sum, row) => sum + (row.width <= cap
                    ? Math.max(row.height, lines(row.note, room - cap - 18)) : row.height + lines(row.note, room)), 0)
                if (height < shortest - 0.5) {
                    shortest = height
                    best = cap
                }
            }
            return best
        }
        width: wide ? tableLoader.width : columnWidth
        spacing: 4

        FontMetrics {
            id: noteMetrics
            font.family: Theme.serifFamily
            font.pixelSize: CheatSheetData.noteSize
        }

        Text {
            width: block.width
            text: block.modelData.title
            color: Theme.sheetAccent
            font.family: Theme.serifFamily
            font.pixelSize: CheatSheetData.titleSize
            font.weight: Font.Bold
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.2
        }
        Rectangle { width: block.width; height: 1; color: Theme.sheetRule }
        Loader {
            id: tableLoader
            active: !!block.modelData.rows
            visible: active
            sourceComponent: Table { spec: block.modelData }
        }
        Repeater {
            id: entries
            model: block.modelData.items ?? []
            delegate: Entry {
                width: block.width
                mathColumn: block.mathColumn
            }
        }
    }

    component Entry: Item {
        id: entry
        required property var modelData
        property real mathColumn
        readonly property real mathWidth: formula.width
        readonly property real mathHeight: formula.height
        readonly property string noteText: modelData.note
        readonly property bool below: formula.width > mathColumn + 0.5
        readonly property real shown: !sheet.hidden || over.hovered ? 1 : 0
        height: Math.max(formula.height, name.y + name.height, noteText ? note.y + note.height : 0)

        HoverHandler { id: over }
        Text {
            id: name
            y: Math.max(0, formula.baselineOffset - baselineOffset)
            width: sheet.nameColumn - 10
            text: entry.modelData.name
            wrapMode: Text.Wrap
            color: Theme.sheetInk
            font.family: Theme.serifFamily
            font.pixelSize: CheatSheetData.noteSize
        }
        Formula {
            id: formula
            x: sheet.nameColumn
            value: entry.modelData.math
            opacity: entry.shown
        }
        Text {
            id: note
            x: sheet.nameColumn + (entry.below ? 0 : entry.mathColumn + 18)
            y: entry.below ? formula.height : name.y
            width: entry.width - x
            // a formula in a note keeps to one line
            text: entry.noteText.replace(/ ([=+−×≈<>≤≥∝]) /g, "\u00A0$1\u00A0").replace(/\//g, "/\u2060")
            wrapMode: Text.Wrap
            color: Theme.sheetMuted
            font.family: Theme.serifFamily
            font.pixelSize: CheatSheetData.noteSize
            opacity: entry.shown
        }
    }

    component Table: Item {
        id: table
        property var spec
        // a model hands nested lists over as wrappers, hence Array.from; the engine has no flatMap
        readonly property var values: {
            const out = []
            const prose = Array.from(spec.prose ?? [])
            const asks = Array.from(spec.asks ?? [0])
            for (const row of Array.from(spec.rows))
                Array.from(row).forEach((value, column) => out.push({ value, prose: prose.includes(column), asks: asks.includes(column) }))
            return out
        }
        readonly property int pointed: {
            let row = -1
            for (let i = 0; over.hovered && i < cells.count; ++i)
                if (cells.itemAt(i).y <= over.point.position.y - grid.y) row = Math.floor(i / grid.columns)
            return row
        }
        width: grid.width
        height: grid.y + grid.height + 7

        HoverHandler { id: over }
        FontMetrics {
            id: headMetrics
            font.family: Theme.serifFamily
            font.pixelSize: CheatSheetData.headSize
        }
        Grid {
            id: grid
            y: 3
            columns: table.spec.head.length
            columnSpacing: 20
            rowSpacing: 8
            verticalItemAlignment: Grid.AlignVCenter
            Repeater {
                model: table.spec.head
                delegate: Text {
                    required property string modelData
                    text: modelData
                    color: Theme.sheetMuted
                    font.family: Theme.serifFamily
                    font.pixelSize: CheatSheetData.headSize
                    font.weight: Font.DemiBold
                }
            }
            Repeater {
                id: cells
                model: table.values
                delegate: Loader {
                    id: cell
                    required property var modelData
                    required property int index
                    opacity: !sheet.hidden || modelData.asks || Math.floor(index / grid.columns) === table.pointed ? 1 : 0
                    sourceComponent: cell.modelData.prose ? proseCell : mathCell
                    Component {
                        id: proseCell
                        Text {
                            width: Math.min(230, implicitWidth)
                            bottomPadding: 4   // onto the formulas' baseline
                            text: cell.modelData.value
                            wrapMode: Text.Wrap
                            color: cell.modelData.asks ? Theme.sheetInk : Theme.sheetMuted
                            font.family: Theme.serifFamily
                            font.pixelSize: CheatSheetData.noteSize
                        }
                    }
                    Component {
                        id: mathCell
                        Formula { value: cell.modelData.value }
                    }
                }
            }
        }
        Rectangle {
            y: grid.y + headMetrics.height + grid.rowSpacing / 2
            width: table.width
            height: 1
            color: Theme.sheetRule
        }
        Rectangle { anchors.bottom: parent.bottom; width: table.width; height: 1; color: Theme.sheetRule }
    }

    component Formula: Item {
        id: formula
        property var value: ""
        readonly property var parts: typeof value === "string" ? [value] : Array.from(value)
        readonly property real ascent: {
            let most = 0
            for (const part of row.children) most = Math.max(most, part.baselineOffset)
            return most
        }
        readonly property real descent: {
            let most = 0
            for (const part of row.children) most = Math.max(most, part.height - part.baselineOffset)
            return most
        }
        width: row.width
        height: ascent + descent
        baselineOffset: ascent

        Row {
            id: row
            Repeater {
                model: formula.parts
                delegate: Loader {
                    id: part
                    required property var modelData
                    y: formula.ascent - baselineOffset
                    baselineOffset: (item as Item)?.baselineOffset ?? 0
                    sourceComponent: typeof modelData === "string" ? textPart : modelData.m ? matrixPart : fractionPart
                    Component {
                        id: textPart
                        MathText { source: part.modelData }
                    }
                    Component {
                        id: fractionPart
                        Fraction { numerator: part.modelData[0]; denominator: part.modelData[1] }
                    }
                    Component {
                        id: matrixPart
                        Matrix { rows: part.modelData.m }
                    }
                }
            }
        }
    }

    component MathText: Text {
        property string source
        text: CheatSheetData.markup(source)
        textFormat: Text.RichText
        color: Theme.sheetInk
        font.family: Theme.mathFamily
        font.pixelSize: CheatSheetData.mathSize
    }

    component Fraction: Item {
        id: fraction
        property string numerator
        property string denominator
        width: Math.max(upper.width, lower.width) + 6
        height: lower.y + lower.height
        // the bar sits on the maths axis, 0.286 em above the baseline in Cambria Math
        baselineOffset: bar.y + bar.height / 2 + 0.286 * CheatSheetData.mathSize

        MathText {
            id: upper
            anchors.horizontalCenter: parent.horizontalCenter
            source: fraction.numerator
            font.pixelSize: CheatSheetData.scriptSize
        }
        Rectangle { id: bar; y: upper.height + 1; width: fraction.width; height: 1.2; color: Theme.sheetInk }
        MathText {
            id: lower
            anchors.horizontalCenter: parent.horizontalCenter
            y: bar.y + bar.height + (/[\^²³]/.test(source) ? 4 : 1)   // a power stands clear of the bar
            source: fraction.denominator
            font.pixelSize: CheatSheetData.scriptSize
        }
    }

    component Matrix: Item {
        id: matrix
        property var rows: []
        width: grid.x * 2 + grid.width
        height: grid.height + 4
        baselineOffset: height / 2 + 0.286 * CheatSheetData.mathSize

        Delimiter { glyph: "("; height: matrix.height }
        Grid {
            id: grid
            x: 11
            y: 2
            columns: matrix.rows.length ? matrix.rows[0].length : 1
            columnSpacing: 12
            horizontalItemAlignment: Grid.AlignHCenter
            Repeater {
                model: Array.from(matrix.rows).reduce((all, row) => all.concat(Array.from(row)), [])
                delegate: MathText {
                    required property string modelData
                    source: modelData
                    font.pixelSize: CheatSheetData.scriptSize
                }
            }
        }
        Delimiter { anchors.right: parent.right; glyph: ")"; height: matrix.height }
    }

    // stretched only upright, so its strokes stay thin
    component Delimiter: Item {
        id: delimiter
        property alias glyph: shape.text
        width: shape.width
        Text {
            id: shape
            color: Theme.sheetInk
            font.family: Theme.mathFamily
            font.pixelSize: CheatSheetData.mathSize
            transform: Scale { yScale: delimiter.height / Math.max(1, shape.height) }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App
import "magic.js" as Magic

Skin {
    id: look
    required property Playground control
    takes: true
    watches: true
    readonly property Item paper: control.under ?? look

    property bool brushing: false
    onBrushingChanged: App.setPointer(control, brushing ? "qrc:/App/resources/themes/ink/brush-pointer.webp" : "", 3, 29)
    Component.onDestruction: App.setPointer(control, "", 0, 0)
    // started, never restarted, so the paper is asked at most 30 times a second
    Timer { id: paced; interval: 34; onTriggered: look.feel() }
    function feel() {
        const at = control.pointer
        brushing = control.held || control.pointed && !control.covered && control.page !== "player"
                   && at.x >= 0 && at.y >= Ui.barHeight && at.x < width && at.y < height && App.emptyAt(control, at.x, at.y)
    }
    // what lies under a resting pointer changes as the page scrolls or a popup opens
    Connections { target: Ui; function onScrolledChanged() { paced.start() } }
    Connections { target: look.Overlay.overlay; function onChildrenChanged() { paced.start() } }

    // the sheet of the go under way, which takes further strokes for a moment
    property InkSheet open: null

    function begin(x, y) {
        if (!open) open = leaf.createObject(sheets)
        pause.stop()
        open.begin(x, y)
    }
    function end() {
        if (!open) return
        if (open.lift()) pause.restart()
    }
    function read() {
        const sheet = open
        open = null
        if (!sheet || Theme.reduceMotion) return
        const what = Magic.recognise(sheet.strokes)
        if (what !== "") call(what, sheet)
    }
    function call(what, sheet) {
        if (what === "dragon") {
            Secrets.find("i-word")
            return Secrets.call("i-dragon")
        }
        if (what === "circle" || what === "moon") Secrets.find("i-moon")
        else if (what === "tiger") Secrets.find("i-tiger")
        else if (["rain", "snow", "carp", "swallows", "petals", "horse"].includes(what)) Secrets.find("i-word")
        const around = Magic.box(sheet.strokes)
        sheet.heart = Qt.point(around.cx / Math.max(1, width), around.cy / Math.max(1, height))
        sheet.run()
        drops.createObject(sheets, { kind: what, strokes: sheet.strokes, area: Qt.rect(around.x, around.y, around.w, around.h), z: 1 })
        wonders.createObject(living, { kind: what, area: Qt.rect(around.x, around.y, around.w, around.h) })
    }
    function clear() {
        pause.stop()
        open = null
        for (const item of Array.from(sheets.children).concat(Array.from(living.children))) item.destroy()
    }

    Connections {
        target: look.control
        function onPressed(x, y) { look.begin(x, y) }
        function onMoved(x, y) { look.open?.move(x, y) }
        function onReleased(x, y) { look.end() }
        function onPointerChanged() { paced.start() }
        function onPointedChanged() { paced.start() }
        function onHeldChanged() { paced.start() }
        function onPageChanged() { look.clear(); paced.start() }
        function onCoveredChanged() {
            if (look.control.covered) look.clear()
            paced.start()
        }
    }
    Timer { id: pause; interval: 850; onTriggered: look.read() }

    Item { id: living; parent: look.paper; anchors.fill: parent }
    Item { id: sheets; anchors.fill: parent }

    Component {
        id: leaf
        InkSheet {
            id: page
            width: look.width
            height: look.height
            onDried: {
                if (look.open === page) look.open = null
                page.destroy()
            }
        }
    }
    Component {
        id: drops
        InkDrops { anchors.fill: parent }
    }
    Component {
        id: wonders
        InkWonder { width: look.width; height: look.height }
    }
}

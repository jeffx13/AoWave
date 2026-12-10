import QtQuick
import App

Item {
    id: panel
    property Item before: null
    property real lap: Ui.sp(22)
    property real unit: 100
    property real grow: 1
    x: before ? before.x + before.width - lap : 0
    width: grow * unit

    // lean of the sides, above 0 in at top left and foot right, below 0 at the other ends
    property real left_: 0
    property real right_: 0
    property real progress: 0
    property color ground: "#1b1718"
    property color fill: Theme.night ? "#ebe3d5" : "#fffdf8"
    property bool rush: false
    property alias poster: art
    property real posterHigh: 1
    property real posterWide: 0.45
    property real gap: Ui.sp(12)
    readonly property real wordsX: art.x + art.width + gap
    readonly property real wordsWide: Math.max(0, Math.min(rightAt(0), rightAt(height)) - Ui.sp(8) - wordsX)
    readonly property real barHigh: progress > 0 ? Ui.sp(7) + 2 : 0
    function leftAt(y) { return left_ >= 0 ? left_ * (1 - y / height) : -left_ * y / height }
    function rightAt(y) { return width - (right_ >= 0 ? right_ * y / height : -right_ * (1 - y / height)) }
    // where two overlap, the one that is seen takes the pointer
    containmentMask: QtObject {
        function contains(at: point): bool { return at.y >= 0 && at.y <= panel.height && at.x >= panel.leftAt(at.y) && at.x <= panel.rightAt(at.y) }
    }

    MangaCut {
        anchors.fill: parent
        fill: panel.ground
        a: Qt.point(panel.leftAt(0), 0)
        b: Qt.point(panel.rightAt(0), 0)
        c: Qt.point(panel.rightAt(height), height)
        d: Qt.point(panel.leftAt(height), height)
    }
    MangaCut {
        x: 0
        y: 3
        width: panel.width
        height: panel.height - 6
        fill: panel.fill
        a: Qt.point(panel.leftAt(y) + 3, 0)
        b: Qt.point(panel.rightAt(y) - 3, 0)
        c: Qt.point(panel.rightAt(panel.height - 3) - 3, height)
        d: Qt.point(panel.leftAt(panel.height - 3) + 3, height)
    }
    Item {
        x: Math.max(panel.leftAt(0), panel.leftAt(panel.height)) + 3
        y: 3
        width: art.width + Ui.sp(24)
        height: panel.height - 6
        clip: true
        visible: panel.rush
        MangaFx {
            anchors.fill: parent
            mode: 0
            from: Qt.point(width / 2, height / 2)
            to: Qt.point(width * 0.3, height * 0.3)
            paper: panel.fill
        }
    }
    MangaPoster {
        id: art
        x: Math.max(panel.leftAt(0), panel.leftAt(panel.height)) + Ui.sp(14)
        y: Math.round((panel.height - panel.barHigh - height) / 2)
        boxHigh: (panel.height - panel.barHigh - Ui.sp(16)) * panel.posterHigh
        boxWide: panel.width * panel.posterWide
    }
    Item {
        visible: panel.progress > 0
        y: panel.height - height
        width: panel.width
        height: panel.barHigh
        MangaCut {
            anchors.fill: parent
            fill: "#1b1718"
            a: Qt.point(panel.leftAt(parent.y), 0)
            b: Qt.point(panel.rightAt(parent.y), 0)
            c: Qt.point(panel.rightAt(panel.height), height)
            d: Qt.point(panel.leftAt(panel.height), height)
        }
        MangaCut {
            y: 2
            width: parent.width * panel.progress
            height: parent.height - 2
            fill: "#00a0e9"
            a: Qt.point(Math.min(width, panel.leftAt(parent.y + 2)), 0)
            b: Qt.point(Math.min(width, panel.rightAt(parent.y + 2)), 0)
            c: Qt.point(Math.min(width, panel.rightAt(panel.height)), height)
            d: Qt.point(Math.min(width, panel.leftAt(panel.height)), height)
        }
    }
}

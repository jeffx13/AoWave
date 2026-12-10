import QtQuick
import App

Item {
    id: well
    property real level: 0
    property color ink: Theme.textPrimary
    property bool moves: true
    clip: true
    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: Math.max(0, parent.height * well.level - Ui.sp(6)); color: well.ink }
    Picture {
        readonly property SlowClock clock: SlowClock { on: well.moves && well.visible && Theme.alive }
        x: -Ui.sp(26) * (clock.time / 1.1 % 1)
        y: parent.height * (1 - well.level) - 1
        width: parent.width + Ui.sp(26)
        height: Ui.sp(7) + 1
        source: "data:image/svg+xml;utf8," + "<svg xmlns='http://www.w3.org/2000/svg' width='26' height='7' viewBox='0 0 26 7'><path d='M0 3C4 0 8 0 13 3S22 6 26 3V7H0z' fill='" + (String(well.ink).length > 7 ? "#" + String(well.ink).slice(3) : well.ink) + "'/></svg>"
        sourceSize: Qt.size(Ui.sp(26), Ui.sp(7))
        fillMode: Image.TileHorizontally
        horizontalAlignment: Image.AlignLeft
    }
}

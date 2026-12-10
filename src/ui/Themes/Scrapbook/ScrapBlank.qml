pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import App

Item {
    id: card
    readonly property color ink: Theme.night ? "#e6d6b8" : "#6a4a2c"
    ScrapCard {
        size: Qt.size(card.width, card.height)
        corner: Qt.size(Ui.sp(24), Ui.sp(28))
        anchors { fill: parent; margins: -pad }
    }
    component Rule: ShapePath {
        id: rule
        required property size of
        property real off: 0
        readonly property real nick: Ui.sp(26)
        fillColor: "transparent"
        startX: off
        startY: off
        PathLine { x: rule.of.width - rule.off - rule.nick; y: rule.off }
        PathLine { x: rule.of.width - rule.off; y: rule.off + rule.nick * 1.15 }
        PathLine { x: rule.of.width - rule.off; y: rule.of.height - rule.off }
        PathLine { x: rule.off; y: rule.of.height - rule.off }
        PathLine { x: rule.off; y: rule.off }
    }
    Shape {
        id: frame
        readonly property color ink: Qt.alpha(card.ink, 0.8)
        anchors.fill: parent
        layer.enabled: true
        layer.samples: 4
        Rule { of: Qt.size(frame.width, frame.height); strokeColor: frame.ink; off: Ui.sp(16); strokeWidth: 1.6 }
        Rule { of: Qt.size(frame.width, frame.height); strokeColor: frame.ink; off: Ui.sp(21); strokeWidth: 1 }
    }
    Rectangle { x: Ui.sp(42); y: Ui.sp(68); width: Ui.sp(358); height: 1.5; color: card.ink }
    Repeater {
        model: 12
        Item {
            required property int index
            x: Ui.sp(49 + index * 33)
            y: Ui.sp(118)
            Rectangle { anchors.centerIn: parent; width: Ui.sp(23); height: width; radius: width / 2; color: "transparent"; border { width: 1.6; color: card.ink } }
            Text { anchors { horizontalCenter: parent.horizontalCenter; top: parent.bottom; topMargin: Ui.sp(18) } text: parent.index + 1; color: card.ink; font.pixelSize: Ui.tp(Theme.captionSize) }
        }
    }
}

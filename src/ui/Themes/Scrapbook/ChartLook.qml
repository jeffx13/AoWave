pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool dark: Theme.night
    readonly property int count: control.values.length
    // a new pattern each week; by the month one after the other
    readonly property int turn: count > 45 ? 1 : count > 14 ? 7 : 1
    ink: dark ? "#f1e5cf" : "#3f2c18"
    foot: Ui.sp(14)
    room: plot
    ScrapCut { anchors.fill: parent; color: look.dark ? "#4a4036" : "#fbf1d6"; rest: [1, 2, 5, 10] }
    ScrapPic { anchors.fill: parent; name: "graph"; lap: Qt.size(Ui.sp(230), Ui.sp(230)); dim: "graph" }
    ScrapTape { x: -Ui.sp(24); y: Ui.sp(10); width: Ui.sp(84); height: Ui.sp(21); rotation: -45; pattern: "blue"; body: 0.8 }
    Item {
        id: plot
        anchors { fill: parent; leftMargin: Math.max(look.control.aside, Ui.sp(46)); rightMargin: Ui.sp(16); topMargin: Ui.sp(34); bottomMargin: Ui.sp(42) }
        Repeater {
            model: look.count
            delegate: Item {
                id: bar
                required property int index
                readonly property real share: look.control.share(index)
                readonly property bool best: look.control.best === index
                readonly property bool lit: look.control.shown === index
                readonly property real gap: Math.min(Ui.sp(7), look.control.slot * 0.2)
                width: Math.max(2, Math.min(look.control.slot - gap, Ui.sp(64)))
                height: plot.height * share
                x: index * look.control.slot + (look.control.slot - width) / 2
                y: plot.height - height
                visible: share > 0
                ScrapTape {
                    anchors { fill: parent; topMargin: bar.lit ? -Ui.sp(3) : 0; bottomMargin: -2 }
                    visible: bar.width > Ui.sp(5)
                    upright: true
                    pattern: bar.best ? "asters" : ["blue", "yellow", "mint", "pink", "garden"][Math.floor((bar.index + 3) / look.turn) % 5]
                    body: 1
                }
                Rectangle { anchors.fill: parent; visible: bar.width <= Ui.sp(5); color: bar.best ? look.pal.primary : look.pal.accent; opacity: bar.lit ? 1 : 0.85 }
                ScrapCut {
                    visible: bar.best
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.top; bottomMargin: -Ui.sp(4) }
                    width: most.implicitWidth + Ui.sp(18)
                    height: Ui.sp(22)
                    rotation: -3
                    color: look.pal.chosen
                    cut: [0.02, 0, 1, 0.08, 0.97, 1, 0, 0.92]
                    casts: false
                    Text { id: most; anchors.centerIn: parent; text: look.control.bestText; color: Scenes.tabInk; font.pixelSize: Ui.tp(Theme.captionSize) }
                }
            }
        }
    }
    ScrapStroke { anchors { left: parent.left; right: parent.right } y: plot.y + plot.height - Ui.sp(4); height: Ui.sp(8); ink: look.ink }
    Repeater {
        model: look.control.labels.length
        Rectangle {
            required property int index
            visible: (look.control.labels[index] ?? "") !== ""
            x: plot.x + (index + 0.5) * look.control.slot
            y: plot.y + plot.height + Ui.sp(3)
            width: 1.5
            height: Ui.sp(7)
            color: look.ink
        }
    }
}

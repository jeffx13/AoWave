import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool current: control.current
    readonly property color hue: Scenes.tabs[[0, 1, 2, 4, 5, 3][Math.max(0, control.place) % 6]]
    ink: current ? Scenes.tabInk : pal.text
    property real out: current ? Ui.sp(9) : control.hovered ? Ui.sp(5) : -Ui.sp(2)
    Behavior on out { NumberAnimation { duration: Theme.dur(150); easing.type: Easing.OutCubic } }
    Item {
        x: -look.out
        y: Ui.sp(1.5)
        width: parent.width + look.out + (look.current ? Ui.sp(14) : 0)
        height: parent.height - Ui.sp(3)
        ScrapShade { anchors.fill: parent; radius: Ui.sp(6); fall: [1, 2, 1, 3] }
        Rectangle {
            anchors.fill: parent
            topLeftRadius: Ui.sp(6)
            bottomLeftRadius: Ui.sp(6)
            color: look.hue
            Rectangle {
                visible: !look.current
                anchors { fill: parent; leftMargin: Ui.sp(6) }
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: look.pal.card }
                    GradientStop { position: 0.7; color: look.pal.card }
                    GradientStop { position: 1; color: Qt.darker(look.pal.card, 1.08) }
                }
            }
        }
    }
}

import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property int place: [MainWindow.Browse, MainWindow.Details, MainWindow.Library, MainWindow.Player, MainWindow.Downloads, MainWindow.History, MainWindow.Settings].indexOf(control.page)
    readonly property bool on: control.isSelected && place >= 0
    readonly property bool away: Ui.film && control.glow < 0.7
    readonly property color gold: "#ecd79b"
    // beside a video the tab itself is dark
    ink: on ? (away ? Scenes.dulled(gold, 0.85, 1) : Scenes.dulled(Qt.color(Scenes.tabInk), control.glow, 1))
       : control.hovered ? "#fff3c9" : Scenes.dulled(gold, control.glow, away ? 0.7 : 1)
    wordInk: on ? ink : null
    Item {
        visible: look.place >= 0
        readonly property real edge: look.control.width - (Ui.sp(62) - look.width) / 2
        x: look.on ? -Ui.sp(3) : edge - Ui.sp(5)
        y: Ui.sp(look.on ? 3 : 8)
        width: look.on ? edge + Ui.sp(27) - x : Ui.sp(look.control.hovered ? 24 : 18)
        height: parent.height - 2 * y
        Behavior on width { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
        ScrapShade { anchors.fill: parent; radius: Ui.sp(4); dark: true; fall: look.on ? [1, 2, 3, 6] : [1, 2, 2, 3] }
        ScrapPic {
            anchors.fill: parent
            name: "stock"
            lap: Qt.size(Ui.sp(240), Ui.sp(120))
            wash: Scenes.dulled(Qt.color(Scenes.tabs[Math.max(0, look.place)]), look.away ? 0.42 : look.control.glow, look.away ? 0.7 : 1)
            corners: look.on ? Qt.vector4d(2, 5, 5, 2) : Qt.vector4d(0, 4, 4, 0)
        }
        Rectangle {
            visible: !look.on
            width: Ui.sp(7)
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#70000000" }
                GradientStop { position: 1; color: "#00000000" }
            }
        }
    }
}

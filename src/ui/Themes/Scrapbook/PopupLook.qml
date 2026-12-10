pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property PopupBack control
    readonly property bool dark: overlay || Theme.night
    readonly property bool panel: overlay && control.kind === "panel"
    readonly property bool bare: overlay && control.kind === "box"
    ScrapCut {
        visible: !look.panel
        anchors.fill: parent
        transform: Scale {
            origin.x: look.control.hook > 0 ? look.control.hook : Ui.sp(30)
            xScale: 0.7 + 0.3 * look.control.unrolled
            yScale: 0.06 + 0.94 * look.control.unrolled
        }
        dark: look.dark
        color: look.bare ? Qt.alpha("#2b2420", Math.max(0.9, look.control.strength)) : Scenes.inks(look.dark).slip
        line: look.pal.line
        edge: 1
        rest: look.control.dialog ? [2, 4, 14, 34] : [1, 2, 9, 20]
    }
    Rectangle { visible: look.control.dialog && !look.overlay; x: Ui.sp(15); width: 1.5; height: parent.height; color: Scenes.inks(look.dark).redRule }
    Loader {
        anchors.fill: parent
        active: look.panel
        sourceComponent: Item {
            ScrapShade { anchors.fill: parent; dark: true; fall: [2, 6, 10, 44]; opacity: look.control.strength }
            ScrapPic { anchors.fill: parent; name: "black"; lap: Qt.size(Ui.sp(560), Ui.sp(560)); dark: true; opacity: look.control.strength }
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border { width: 1.5; color: "#24fff1da" }
            }
            Rectangle { visible: look.control.rail > 0; anchors { top: parent.top; bottom: parent.bottom; margins: Ui.sp(22) } x: look.control.rail; width: 1.5; color: look.pal.line }
            ScrapCorners { anchors.fill: parent; size: Ui.sp(50); out: Ui.sp(8); dark: true }
        }
    }
    ScrapTape {
        id: strip
        property real pressed: 1
        readonly property bool atEnd: look.control.hook > look.width * 0.6
        visible: look.control.kind === "menu" && !look.control.dialog && look.width > Ui.sp(90) && look.height > Ui.sp(90)
        x: atEnd ? look.width - Ui.sp(96) : Ui.sp(26)
        y: -Ui.sp(12)
        width: Ui.sp(66)
        height: Ui.sp(19)
        rotation: atEnd ? 5 : -4
        pattern: ["yellow", "blue", "pink", "mint"][Scenes.pick(Math.round(look.width), 4)]
        transform: Scale { xScale: strip.pressed }
        onVisibleChanged: if (visible) press.restart()
        SequentialAnimation {
            id: press
            PropertyAction { target: strip; property: "pressed"; value: 0 }
            PauseAnimation { duration: Theme.dur(130) }
            NumberAnimation { target: strip; property: "pressed"; to: 1; duration: Theme.dur(200); easing.type: Easing.OutBack } // uilint: ok a strip of tape pressed on
        }
    }
}

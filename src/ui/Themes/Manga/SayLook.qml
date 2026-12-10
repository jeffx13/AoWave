import QtQuick
import App

Skin {
    id: look
    required property CommentRow control
    readonly property bool first: control.balloon === Theme.look.balloons.best
    MangaBalloon {
        anchors.fill: parent
        fill: look.pal.card
        line: look.pal.key
        rim: look.first ? 4 : 3
        round: Ui.sp(look.first ? 44 : 30)
        shaded: false
        side: true
        tail: Ui.sp(look.first ? 38 : 35)
    }
    MangaBurst {
        visible: look.first
        x: parent.width + Ui.sp(26) - width
        y: -Ui.sp(18)
        width: Ui.sp(84)
        height: Ui.sp(73)
        rays: 17
        size: 20
        fill: Theme.night ? "#f5d800" : "#ffe200"
        ink: "#1b1718"
        text: look.control.likesText
    }
}

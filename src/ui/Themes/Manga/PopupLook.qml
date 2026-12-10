pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property PopupBack control
    readonly property bool asks: control.kind === "ask"
    readonly property bool film: overlay && control.kind !== "menu" && !asks
    transformOrigin: Item.Top
    MangaBalloon {
        visible: !look.film && !look.control.dialog
        anchors.fill: parent
        fill: look.pal.raised
        line: look.pal.key
        tail: look.control.hook >= 0 ? Math.max(Ui.sp(30), Math.min(width - Ui.sp(30), look.control.hook)) : -1
    }
    Item {
        visible: !look.film && look.control.dialog && !look.asks
        anchors.fill: parent
        Rectangle { x: Ui.sp(9); y: Ui.sp(10); width: parent.width; height: parent.height; color: Theme.night ? "#99000000" : "#1b1718" }
        Rectangle { anchors.fill: parent; color: look.pal.raised; border { width: 4; color: look.pal.key } }
    }
    Loader {
        anchors { fill: parent; leftMargin: -Ui.sp(36); rightMargin: anchors.leftMargin; topMargin: -Ui.sp(30); bottomMargin: anchors.topMargin }
        active: look.asks
        sourceComponent: MangaShout { fill: look.pal.raised; line: look.pal.key }
    }
    component Ring: Rectangle {
        property int out: 0
        anchors { fill: parent; margins: -out }
        color: "transparent"
        border.color: "#1b1718"
    }
    Item {
        id: sheet
        visible: look.film
        anchors.fill: parent
        readonly property bool big: look.control.kind === "panel"
        readonly property int wide: Ui.sp(6)
        readonly property int out: big ? wide + 6 : 4
        Rectangle { visible: sheet.big; x: parent.width + sheet.out; y: Ui.sp(9); width: Ui.sp(13); height: parent.height + Ui.sp(18); color: "#a61b1718" }
        Rectangle { visible: sheet.big; x: Ui.sp(7); y: parent.height + sheet.out; width: parent.width + sheet.out - x; height: Ui.sp(27) - sheet.out; color: "#a61b1718" }
        MangaPaper { anchors.fill: parent; dark: true; color: "#1c191b"; opacity: look.control.strength }
        MangaPane { visible: look.control.rail > 0; width: look.control.rail; height: parent.height; blank: true; over: true; still: "transparent"; light: 1; opacity: 0.16; pitch: 4 }
        Rectangle { visible: look.control.rail > 0; x: look.control.rail; width: Ui.sp(4); height: parent.height; color: "#f7f1e6" }
        Ring { out: sheet.big ? 3 : 0; border.width: sheet.big ? 3 : 0 }
        Ring { out: sheet.big ? sheet.wide + 3 : 2; border { width: sheet.big ? sheet.wide : 2; color: "#f7f1e6" } }
        Ring { out: sheet.out; border.width: sheet.big ? 3 : 2 }
    }
}

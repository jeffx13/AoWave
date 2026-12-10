import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property ChipBack control
    readonly property Chip chip: control.parent as Chip
    readonly property AppComboBox box: control.parent as AppComboBox
    readonly property bool tag: control.use === "option" || !!chip && chip.trailing === "" && !chip.checkable && !chip.removable && chip.iconName === ""
    readonly property bool framed: box ? box.framed : !!chip && (chip.checkable && !tag || !control.interactive)
    readonly property bool lined: !!chip && chip.trailing !== "" && control.picked
    inset: tag && control.interactive ? Ui.sp(5) : 0
    readonly property bool full: !tag && (control.held || control.hovered || (control.picked && !lined && !box))
    ink: full ? pal.chosenInk : control.tint.a > 0 ? (Theme.contrast(control.tint, pal.paper) > 4.5 ? control.tint : pal.text)
         : tag && control.interactive && !control.hovered && !control.picked ? pal.sub : pal.text
    InkStroke {
        visible: look.framed
        anchors.fill: parent
        name: "frame-" + (look.chip ? 1 + Scenes.pick(look.chip.label, 4) : 3)
        rim: Ui.sp(10)
        ink: look.control.tint.a > 0 ? look.control.tint : look.pal.text
        opacity: look.control.interactive ? 0.72 : 0.45
    }
    InkStroke {
        visible: look.lined
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Ui.sp(6); rightMargin: Ui.sp(8) }
        height: Ui.sp(9)
        name: "stroke-2"
        ink: look.pal.text
    }
    Tinted {
        visible: look.tag && look.control.interactive
        readonly property bool ticked: look.control.picked
        // beside its word, also where a row of them is stretched
        x: (look.chip ? (look.width - look.chip.implicitWidth) / 2 : 0) + Ui.sp(ticked ? -5 : 1)
        anchors.verticalCenter: parent.verticalCenter
        width: Ui.sp(ticked ? 17 : 8)
        height: width
        source: "qrc:/App/resources/themes/ink/" + (ticked ? "tick.svg" : look.chip && Scenes.pick(look.chip.label, 2) ? "dot-1.webp" : "dot-3.webp")
        ink: ticked ? look.pal.primary : look.pal.text
    }
    InkStroke {
        visible: run > 0
        anchors { fill: parent; leftMargin: -Ui.sp(8); rightMargin: -Ui.sp(8); topMargin: -1; bottomMargin: -1 }
        rim: Ui.sp(20)
        ink: look.pal.chosen
        run: look.full ? 1 : 0
        Behavior on run { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
    }
}

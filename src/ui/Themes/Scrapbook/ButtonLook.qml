import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property AppButton control
    readonly property bool dark: overlay || Theme.night
    readonly property var inks: Scenes.inks(dark)
    property real lift: control.hovered && control.enabled && !control.down && !control.flat ? 1 : 0
    Behavior on lift { NumberAnimation { duration: Theme.dur(130); easing.type: Easing.OutCubic } }
    readonly property bool barred: (control.parent?.parent?.parent as SelectionBar) !== null
    // a disabled one fades as a whole, so it gets plain paper and the strongest ink
    readonly property bool coloured: control.primary && control.enabled
    ink: !control.enabled ? (dark ? "#ffffff" : "#000000") : control.primary ? "#ffffff" : control.on ? "#2f251c"
         : control.flat ? (control.destructive ? pal.bad : control.hovered || overlay || barred ? pal.text : pal.sub)
         : control.destructive ? pal.link : pal.text

    ScrapCut {
        visible: !look.control.flat
        anchors { fill: parent; topMargin: -2 * look.lift; bottomMargin: 2 * look.lift }
        rotation: -1.2 * look.lift
        dark: look.dark
        cut: Scenes.cuts[Scenes.pick(look.control.text + look.control.iconName, 3)]
        color: look.coloured ? look.pal.primary : look.control.on ? look.pal.chosen
             : look.control.destructive ? Qt.tint(look.pal.card, Qt.alpha(look.pal.primary, 0.16)) : look.pal.card
        lit: look.dark && !look.coloured && !look.control.on
        rest: look.control.down ? [0, 2, 0, 1] : [1, 1.2, 2, 6]
        raised: [1, 2, 6, 12]
        lift: look.lift
    }
    ScrapStroke {
        visible: look.control.flat && shown > 0
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Ui.sp(8); rightMargin: Ui.sp(8); bottomMargin: Ui.sp(2) }
        height: Ui.sp(7)
        ink: look.pal.chosen
        shown: look.control.flat && look.control.hovered && look.control.enabled ? 1 : 0
    }
    Binding { target: look.control.contentItem; property: "rotation"; value: -1.2 * look.lift }
    Binding { target: look.control; property: "bottomPadding"; value: 4 * look.lift }
}

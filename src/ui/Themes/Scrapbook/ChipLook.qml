pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property ChipBack control
    readonly property bool dark: overlay || Theme.night
    readonly property bool filed: control.filed >= 0
    readonly property bool open: control.held || control.picked
    readonly property color hue: Scenes.tabs[[1, 4, 2, 0, 5, 3, 6][Math.max(0, control.filed) % 7]]
    property real lift: control.interactive && !filed && control.hovered ? 1 : 0
    Behavior on lift { NumberAnimation { duration: Theme.dur(130); easing.type: Easing.OutCubic } }
    readonly property color sheet: control.use === "tag" ? Scenes.inks(dark).tag : control.use === "shelf" ? Scenes.inks(dark).list : pal.card
    ink: filed ? (open ? Scenes.tabInk : pal.text)
         : control.tint.a > 0 && !control.picked ? (Theme.contrast(control.tint, pal.card) > 4.5 ? control.tint : pal.text)
         : control.picked ? Scenes.tabInk : pal.text

    Loader {
        anchors.fill: parent
        active: !look.filed
        sourceComponent: ScrapCut {
            anchors { fill: parent; topMargin: -2 * look.lift; bottomMargin: 2 * look.lift }
            dark: look.dark
            cut: Scenes.cuts[Scenes.pick(Math.round(look.width), 3)]
            color: look.control.picked ? look.pal.chosen
                 : look.control.interactive ? look.sheet : Scenes.inks(look.dark).tag
            lit: look.dark && !look.control.picked
            rest: [1, 1.2, 2, 6]
            raised: [1, 2, 6, 12]
            lift: look.lift
        }
    }
    Loader {
        readonly property Item chip: look.control.parent
        active: look.filed && (chip.x === 0 || look.control.filed === 0)
        x: -Ui.sp(4) - chip.x
        y: parent.height - Ui.sp(4)
        width: (chip.parent?.width ?? 0) + Ui.sp(8)
        height: Ui.sp(9)
        sourceComponent: ScrapStroke { ink: Qt.alpha(look.pal.text, 0.5) }
    }
    Loader {
        anchors.fill: parent
        active: look.filed
        sourceComponent: ScrapFile { hue: look.hue; open: look.open; hovered: look.control.hovered; dark: look.dark }
    }
}

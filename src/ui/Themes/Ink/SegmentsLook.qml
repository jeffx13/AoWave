import QtQuick
import App

Skin {
    id: look
    required property Segmented control
    readonly property int hot: {
        const at = hover.hovered ? hover.point.position.x : -1
        return control.parts.findIndex((part, i) => at >= control.offset(i) && at < control.offset(i) + control.widths[i])
    }
    ink: pal.chosenInk
    // the stroke reaches past its part, and its frayed ends stay clear of the word
    readonly property real past: Ui.sp(8)
    function fray(part) {
        const free = ((control.widths[part] ?? 0) - (control.own[part] ?? 0) + control.pad) / 2 + past
        return Math.max(Ui.sp(9), Math.min(Ui.sp(20), free))
    }
    HoverHandler { id: hover }
    InkStroke {
        visible: look.hot >= 0 && look.hot !== look.control.at
        x: look.control.offset(look.hot) - look.past
        width: (look.control.widths[look.hot] ?? 0) + 2 * look.past
        height: parent.height
        rim: look.fray(look.hot)
        ink: Qt.alpha(look.pal.text, 0.2)
    }
    InkStroke {
        visible: look.control.at >= 0
        x: look.control.offset(look.control.at) - look.past
        width: (look.control.widths[look.control.at] ?? 0) + 2 * look.past
        height: parent.height
        rim: look.fray(look.control.at)
        ink: look.pal.chosen
        readonly property int at: look.control.at
        onAtChanged: stroke.restart()
        NumberAnimation on run { id: stroke; from: 0; to: 1; duration: Theme.dur(160); easing.type: Easing.OutCubic }
    }
}

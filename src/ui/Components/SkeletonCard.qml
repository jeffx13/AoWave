pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: card
    property real aspectRatio: Ui.coverAspect
    property int place: 0
    // its column, so a wave can run through a row
    property int across: place
    // how far it lies over a cover that is held down, 0 to 1, else -1
    property real held: -1
    property url cover
    readonly property real framed: Math.round(width * aspectRatio)
    readonly property real footed: held < 0 ? Ui.coverFoot : 0
    Skinned {
        id: wait
        width: parent.width
        height: card.framed + card.footed
        opacity: card.held < 0 || wait.skin?.holds ? 1 : Math.min(1, card.held * 1.5)
        part: "CoverWait"
        control: card
    }
    Repeater {
        model: card.held < 0 ? [0.72, 0.4] : []
        Rectangle {
            required property real modelData
            required property int index
            x: Ui.sp(Theme.look.cover.side)
            y: card.framed + Ui.sp(14) + index * Math.ceil(Ui.tp(Theme.bodySize) * 1.36)
            width: (card.width - 2 * x) * modelData
            height: Ui.sp(9)
            color: Qt.alpha(Theme.look.cover.framed ? Theme.slip.text : Theme.textMuted, 0.2)
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool dark: overlay || Theme.night
    readonly property string stub: control.stub
    readonly property bool ticket: stub !== ""
    inset: ticket ? Ui.sp(88) : 0
    ink: control.current ? "#1f170f" : ticket ? (dark ? "#f1e5cf" : "#30271f") : pal.text
    Loader {
        anchors.fill: parent
        active: !look.ticket
        sourceComponent: Item {
            Rectangle {
                // the panel's settings stand on the card without lines
                visible: look.control.lined && !look.control.current && !look.control.last && !(look.overlay && look.control.parent?.flip !== undefined)
                y: parent.height - height
                width: parent.width
                height: 1.5
                color: Scenes.inks(look.dark).rule
            }
            ScrapCut {
                visible: look.control.current || look.control.selected || look.control.hovered
                anchors.fill: parent
                casts: false
                cut: [0, 0.03, 0.995, 0, 1, 0.97, 0.005, 1]
                color: look.control.current ? (look.overlay ? "#ffd23d" : look.pal.chosen)
                     : look.control.selected ? Qt.alpha(look.pal.chosen, 0.4) : look.overlay ? Theme.overlayFill : Qt.alpha(look.pal.chosen, 0.22)
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: look.ticket
        sourceComponent: ScrapTicket {
            id: card
            Connections { target: look.control; function onTaken() { card.tearOff() } }
            Binding { target: look.control.parent; property: "z"; value: 3; when: card.tearing }
            stub: look.stub
            pattern: ["red", "blue", "gold", "green"][Scenes.placeOf("day", look.control.sheet) % 4]
            punched: look.control.seen
            dated: look.control.sheet > 0
            whole: look.control.whole
            picked: look.control.selected
            y: look.control.hovered ? -2 : 0
            Behavior on y { NumberAnimation { duration: Theme.dur(150) } }
            ScrapPostmark {
                visible: look.control.sheet > 0 && !card.tearing
                x: card.end - width + Ui.sp(2)
                y: card.height - height - Ui.sp(6)
                day: new Date(look.control.sheet * 86400000 + 43200000)
                rotation: [-13, 8, -6, 15, -9][look.control.sheet % 5]
                dark: false
            }
        }
    }
}

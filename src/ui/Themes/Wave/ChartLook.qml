pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    ink: pal.sub
    foot: Ui.sp(4)
    room: plot
    Item {
        id: plot
        anchors { fill: parent; leftMargin: look.control.aside; topMargin: Ui.sp(34); bottomMargin: Ui.sp(22) }
        Repeater {
            model: look.control.values.length
            delegate: Item {
                id: bar
                required property int index
                readonly property real share: look.control.share(index)
                readonly property bool best: look.control.best === index
                readonly property color water: best ? "#b8321c" : Theme.night ? "#2c5f94" : "#1f4a78"
                readonly property bool lit: look.control.shown === index
                readonly property real gap: Math.min(Ui.sp(7), look.control.slot * 0.3)
                x: index * look.control.slot + gap / 2
                width: Math.max(2, Math.min(look.control.slot - gap, Ui.sp(64)))
                height: Math.max(2, plot.height * share)
                y: plot.height - height
                transform: Translate { x: Math.max(0, (look.control.slot - bar.gap - bar.width) / 2) }
                Rectangle {
                    anchors.fill: parent
                    color: bar.share > 0 ? "transparent" : "#8fb9c4"
                    gradient: bar.share > 0 ? shade : null
                    Gradient {
                        id: shade
                        GradientStop { position: 0; color: bar.lit ? Qt.lighter(bar.water, 1.25) : bar.water }
                        GradientStop { position: 0.3; color: bar.lit ? Qt.lighter(bar.water, 1.25) : bar.water }
                        GradientStop { position: 1; color: bar.best ? "#8e2413" : Theme.night ? "#254c78" : "#1b3c69" }
                    }
                }
                Loader {
                    active: bar.share > 0 && bar.width > Ui.sp(8)
                    anchors { left: parent.left; right: parent.right; bottom: parent.top; bottomMargin: -1 }
                    height: Ui.sp(14)
                    sourceComponent: Swell { kind: 1 + bar.index * 2 % 3; period: width; water: bar.lit ? Qt.lighter(bar.water, 1.25) : bar.water; foam: "#fbf4e2" }
                }
                Text {
                    visible: bar.best
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.top; bottomMargin: Ui.sp(15) }
                    text: look.control.bestText
                    color: look.pal.link
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
            }
        }
    }
}

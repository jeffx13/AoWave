pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property real k: Math.min(1, height / Ui.sp(276))
    readonly property real stem: Math.min(Ui.sp(29), control.slot - Ui.sp(3))
    ink: pal.sub
    foot: Ui.sp(14)
    // ms since the chart came up, in which the stems rise one after the other
    property real age: 1e5
    NumberAnimation { id: rising; target: look; property: "age"; from: 0; to: 400 + 11 * look.control.values.length; duration: Theme.dur(to); onFinished: look.age = 1e5 }
    // the first time, the chart is already growing when this look is made
    function sprout() { if (control.grown === 0 || control.grown < 0.5 && !rising.running) rising.restart() }
    Component.onCompleted: sprout()
    Connections {
        target: look.control
        function onGrownChanged() { look.sprout() }
    }
    room: plot
    Item {
        id: plot
        anchors { fill: parent; leftMargin: look.control.aside + Ui.sp(14); topMargin: Ui.sp(62) * look.k; bottomMargin: Ui.sp(34) }
        Repeater {
            model: look.control.values.length
            delegate: Item {
                id: bar
                required property int index
                readonly property real full: Math.min(1, (look.control.values[index] ?? 0) / look.control.peak)
                readonly property real share: full * (1 - Math.pow(1 - Math.max(0, Math.min(1, (look.age - 11 * index) / 360)), 3))
                readonly property bool best: look.control.best === index
                readonly property color shade: best ? (Theme.night ? "#d8553f" : "#a62b1c") : look.pal.text
                x: (index + 0.5) * look.control.slot - width / 2
                width: look.stem
                height: share > 0 ? plot.height * share + Ui.sp(7) : 0
                y: plot.height + Ui.sp(7) - height
                InkStroke {
                    visible: look.control.shown === bar.index
                    anchors { fill: parent; leftMargin: -Ui.sp(7); rightMargin: -Ui.sp(7); topMargin: -Ui.sp(12); bottomMargin: Ui.sp(4) }
                    name: "cover"
                    rim: Ui.sp(14)
                    ink: Qt.alpha(look.pal.text, 0.12)
                }
                Item {
                    visible: bar.share > 0
                    anchors.fill: parent
                    clip: true
                    Tinted { anchors.bottom: parent.bottom; width: parent.width; height: Math.max(Ui.sp(220), bar.height); source: "qrc:/App/resources/themes/ink/stem-" + (1 + bar.index * 7 % 4) + ".webp"; ink: bar.shade }
                }
                Tinted { visible: bar.share > 0; y: -Ui.sp(6); width: parent.width; height: Ui.sp(11); source: "qrc:/App/resources/themes/ink/joint-" + (1 + bar.index * 5 % 4) + ".webp"; ink: bar.shade }
                Loader {
                    active: bar.best && bar.share > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    sourceComponent: Item {
                        Tinted {
                            x: Ui.sp(5) * look.k
                            y: -Ui.sp(12) * look.k
                            width: Ui.sp(96) * look.k
                            height: Ui.sp(73) * look.k
                            source: "qrc:/App/resources/themes/ink/leaves-1.webp"
                            ink: look.pal.text
                            rotation: -16
                            transformOrigin: Item.Left
                        }
                        Tinted {
                            x: -width - Ui.sp(5) * look.k
                            y: -Ui.sp(6) * look.k
                            width: Ui.sp(62) * look.k
                            height: Ui.sp(47) * look.k
                            source: "qrc:/App/resources/themes/ink/leaves-2.webp"
                            ink: look.pal.text
                            rotation: 38
                            transformOrigin: Item.Right
                        }
                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: -Ui.sp(26) * look.k - height
                            width: words.implicitWidth + Ui.sp(18)
                            height: words.implicitHeight + Ui.sp(6)
                            InkStroke { anchors.fill: parent; name: "square-1"; rim: Ui.sp(6); ink: look.pal.primary }
                            Text { id: words; anchors.centerIn: parent; text: look.control.bestText; color: "#fbf3e4"; font.pixelSize: Ui.tp(Theme.bodySize) }
                        }
                    }
                }
            }
        }
        Tinted {
            x: -Ui.sp(12)
            y: parent.height - Ui.sp(3)
            width: parent.width + Ui.sp(18)
            height: Ui.sp(13)
            source: "qrc:/App/resources/themes/ink/stroke-2.webp"
            ink: look.pal.text
        }
    }
}

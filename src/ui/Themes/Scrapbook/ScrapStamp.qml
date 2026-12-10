pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: stamp
    property url cover
    property string label: ""
    // waiting, running, paused, failed or done
    property string stage: "waiting"
    property real share: 0
    property bool seen: false
    readonly property var inks: Scenes.inks(Theme.night)
    readonly property bool done: stage === "done"
    readonly property bool failed: stage === "failed"
    width: Ui.sp(40)
    height: Ui.sp(76)
    Item {
        id: place
        width: parent.width
        height: Ui.sp(59)
        Rectangle {
            visible: stamp.stage === "running" || stamp.stage === "paused"
            anchors.fill: parent
            color: "transparent"
            border { width: 1.5; color: Qt.alpha(Theme.pal.text, 0.42) }
            Rectangle {
                id: fill
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1.5 }
                height: (parent.height - 3) * stamp.share
                color: stamp.inks.blue
                opacity: stamp.stage === "paused" ? 0.5 : 1
                clip: true
                Behavior on height { NumberAnimation { duration: Theme.dur(400) } }
                Repeater {
                    model: 14
                    Rectangle {
                        required property int index
                        x: index * Ui.sp(7) - Ui.sp(42)
                        y: fill.height - Ui.sp(47)
                        width: Ui.sp(2)
                        height: Ui.sp(62)
                        rotation: 38
                        antialiasing: true
                        color: "#4dffffff"
                    }
                }
            }
        }
        // dashes laid one by one, as a dashed Shape keeps its colour through a day or night switch
        Repeater {
            model: !stamp.done && (stamp.stage === "waiting" || stamp.failed) ? 4 : 0
            Item {
                id: side
                required property int index
                readonly property bool across: index < 2
                readonly property real run: across ? place.width : place.height
                readonly property int many: Math.max(2, Math.round(run / Ui.sp(7)))
                x: index === 3 ? place.width - 1.5 : 0
                y: index === 1 ? place.height - 1.5 : 0
                Repeater {
                    model: side.many
                    Rectangle {
                        required property int index
                        readonly property real long_: side.run / (side.many * 1.8 - 0.8)
                        x: side.across ? index * long_ * 1.8 : 0
                        y: side.across ? 0 : index * long_ * 1.8
                        width: side.across ? long_ : 1.5
                        height: side.across ? 1.5 : long_
                        antialiasing: true
                        color: stamp.failed ? Theme.pal.bad : Qt.alpha(Theme.pal.text, 0.42)
                    }
                }
            }
        }
        Tinted {
            visible: stamp.failed
            anchors.centerIn: parent
            width: Ui.sp(28)
            height: width
            source: "qrc:/App/resources/themes/scrapbook/cross.webp"
            ink: Theme.pal.bad
        }
        ScrapPic {
            visible: stamp.done
            anchors { fill: parent; margins: -Ui.sp(4) }
            name: "stamp-paper"
            dim: "box"
            ScrapPoster { anchors { fill: parent; margins: Ui.sp(7) } decodeWidth: 90; source: stamp.cover }
        }
        Tinted {
            visible: stamp.done && stamp.seen
            x: parent.width - Ui.sp(6)
            y: parent.height + Ui.sp(1)
            z: 1
            width: Ui.sp(13)
            height: width
            rotation: -14
            source: "qrc:/App/resources/themes/scrapbook/mark-round.webp"
            ink: Theme.night ? "#efe3cd" : "#2c2624"
        }
    }
    Text {
        y: Ui.sp(61)
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: stamp.label
        elide: Text.ElideRight
        color: stamp.failed ? Theme.pal.bad : Theme.pal.sub
        font.pixelSize: Ui.tp(Theme.captionSize)
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Ui.tp(Theme.captionSize)
    }
}

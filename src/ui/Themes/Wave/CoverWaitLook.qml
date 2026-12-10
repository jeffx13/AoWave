pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property SkeletonCard control
    readonly property real held: control.held
    holds: true
    Loader {
        width: parent.width
        height: look.control.framed
        active: look.held < 0
        sourceComponent: Item {
            Rectangle { x: Ui.sp(2); y: Ui.sp(3); width: parent.width; height: parent.height; color: "#3314233b" }
            Rectangle {
                anchors.fill: parent
                color: Theme.night ? "#efe2c2" : "#fbf4e2"
                border { width: 1.5; color: Theme.night ? "#000000" : "#14233b" }
                Tide { anchors { fill: parent; margins: Ui.sp(4) } place: look.control.across }
            }
        }
    }
    Loader {
        anchors { fill: parent; margins: Ui.sp(4) }
        active: look.held >= 0
        sourceComponent: Item {
            id: deep
            clip: true
            Swell { anchors.fill: parent; lap: 1.3; period: Ui.sp(56); kind: 1; water: "#cc1f4a78"; foam: "#fbf4e2"; crest: height * (1.02 - 1.2 * look.held) }
            Picture {
                property real sway: 0
                x: (deep.width - width) / 2 + Ui.sp(5) * sway
                y: deep.height * (1.15 - 0.92 * look.held * look.held)
                width: deep.width * 0.44
                rotation: 5 * sway
                fillMode: Image.PreserveAspectFit
                mipmap: true
                source: "qrc:/App/resources/themes/wave/koi.webp"
                SequentialAnimation on sway {
                    running: Theme.alive && !Theme.reduceMotion
                    loops: Animation.Infinite
                    NumberAnimation { to: 1; duration: 620; easing.type: Easing.InOutSine }
                    NumberAnimation { to: -1; duration: 620; easing.type: Easing.InOutSine }
                }
            }
        }
    }
}

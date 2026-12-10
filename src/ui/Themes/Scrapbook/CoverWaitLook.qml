pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    holds: true
    Loader {
        anchors.fill: parent
        active: look.control.held < 0
        sourceComponent: Item {
            ScrapCorners { anchors { fill: parent; margins: 1 } size: Ui.sp(26) }
            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -Ui.sp(16)
                text: look.control.place + 1
                color: look.pal.text
                opacity: 0.3
                rotation: -6
                font.pixelSize: Ui.tp(26)
            }
            ScrapHatch { anchors { fill: parent; margins: Ui.sp(9); topMargin: Ui.sp(11); bottomMargin: look.control.footed + Ui.sp(11) } place: look.control.place }
        }
    }
    Loader {
        anchors.fill: parent
        active: look.control.held >= 0
        sourceComponent: Item {
            id: place
            readonly property real up: look.control.held
            // the photo's paper, its picture, what is stuck on it and what is written under it
            readonly property var parts: Array.from(look.control.parent?.parent?.children ?? []).slice(0, 4)
            ScrapCorners { anchors { fill: parent; margins: 1 } size: Ui.sp(26); opacity: Math.min(1, place.up * 4) }
            ScrapPencil {
                width: parent.width * 0.86
                height: width * 0.875
                x: parent.width * 0.07
                y: parent.height * 0.93 - height
                long: parent.width * 0.85
                which: Scenes.pick(look.control.parent?.parent?.width + String(look.control.parent?.parent?.parent?.showTitle), 3)
                pace: 2
                running: place.up > 0.5
            }
            Rectangle {
                width: parent.width
                height: Ui.sp(46)
                y: photo.height * (1 - 0.72 * place.up)
                opacity: Math.min(1, place.up * 3)
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.night ? "#90000000" : "#4d3a2a18" }
                    GradientStop { position: 1; color: "#00000000" }
                }
            }
            Item {
                id: photo
                anchors.fill: parent
                transform: Rotation { origin.x: photo.width / 2; axis { x: 1; y: 0; z: 0 } angle: 74 * place.up }
                Repeater {
                    model: place.parts
                    ShaderEffectSource {
                        required property Item modelData
                        readonly property real edge: Ui.sp(24)
                        x: modelData.x - edge
                        y: modelData.y - edge
                        width: modelData.width + 2 * edge
                        height: modelData.height + 2 * edge
                        sourceItem: modelData
                        sourceRect: Qt.rect(-edge, -edge, width, height)
                        hideSource: true
                    }
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import "../scene.js" as Scene

Skin {
    id: look
    required property ShowNote control
    frame: SlipFrame { left: 40; right: 18; top: 14; bottom: 14 }
    ink: "#14233b"
    Rectangle {
        anchors.fill: parent
        color: "#fbf4e2"
        border { width: 1.5; color: "#14233b" }
        clip: true
        Rectangle { x: 1.5; y: 1.5; width: Ui.sp(24); height: parent.height - 3; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#3f7fb5" } GradientStop { position: 1; color: "#003f7fb5" } } }
        Repeater {
            model: Math.max(0, Math.min(46, Math.round(look.width / Ui.sp(13))))
            Rectangle {
                required property int index
                readonly property real edge: Scene.rnd(index + 0.3)
                x: index % 3 ? Scene.rnd(index * 3.1) * look.width : look.width - Ui.sp(14) * edge
                y: index % 3 === 1 ? look.height - Ui.sp(11) * edge : index % 3 ? Ui.sp(9) * edge - height / 2 : Scene.rnd(index * 3.1) * look.height
                width: Ui.sp(3 + 6 * Scene.rnd(index * 7.7))
                height: width * (0.6 + 0.6 * Scene.rnd(index * 5.3))
                rotation: Scene.rnd(index * 9.1) * 90
                color: index % 4 ? "#d3a23c" : "#e6c06a"
                opacity: 0.75
            }
        }
    }
    Rectangle { x: Ui.sp(11); y: Ui.sp(9); width: Ui.sp(5); height: width; radius: width / 2; color: "#14233b" }
}

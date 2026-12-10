import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool lifted: control.hovered
    ink: "#352c24"
    ScrapCut {
        anchors.fill: parent
        rotation: look.lifted ? 0 : Math.round(look.control.x / Math.max(1, look.width)) % 2 ? 0.5 : -0.5
        Behavior on rotation { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
        color: "#fffdf6"
        rest: [1, 2, 5, 10]
        raised: [2, 3, 9, 18]
        lift: look.lifted ? 1 : 0
        Behavior on lift { NumberAnimation { duration: Theme.dur(160) } }
        Picture {
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Ui.sp(7) }
            height: look.control.tall - Ui.sp(7)
            source: look.control.picture
            fillMode: Image.PreserveAspectCrop
            mipmap: true
            antialiasing: true
        }
    }
    Tinted {
        id: ring
        property real shown: look.control.chosen ? 1 : 0
        Behavior on shown { NumberAnimation { duration: Theme.dur(180) } }
        visible: shown > 0
        opacity: shown
        // round the picture only, since an oval round the whole print runs through its words
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: -Ui.sp(7) }
        height: look.control.tall + Ui.sp(14)
        source: "qrc:/App/resources/themes/scrapbook/ring.webp"
        ink: Theme.night ? "#ff6b55" : "#cf3a2b"
    }
}

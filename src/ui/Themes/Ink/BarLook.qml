import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property ProgressLine control
    readonly property bool failed: control.stage === "failed"
    readonly property real thick: control.onPicture ? Math.max(Ui.sp(5), height) : Math.max(Ui.sp(9), height)
    readonly property int kind: Math.floor(Math.random() * 4)
    property real come: 1
    function arrive() {
        if (!Scenes.fresh() || control.onPicture) return
        until.duration = Theme.dur(90 + 25 * Math.max(0, Math.min(12, Math.round(mapToItem(null, 0, 0).y / Ui.sp(90)))))
        coming.restart()
    }
    onVisibleChanged: if (visible) Qt.callLater(arrive)
    Component.onCompleted: Qt.callLater(arrive)
    SequentialAnimation {
        id: coming
        PropertyAction { target: look; property: "come"; value: 0 }
        PauseAnimation { id: until }
        NumberAnimation { target: look; property: "come"; to: 1; duration: Theme.dur(270); easing.type: Easing.OutCubic }
    }
    InkStroke {
        visible: !look.control.onPicture
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Ui.sp(8)
        name: "hair"
        part: Math.min(1, width / Ui.sp(600))
        ink: look.pal.text
        opacity: 0.55
    }
    InkStroke {
        visible: look.control.share > 0
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Math.min(look.control.share, 0.01) * Ui.sp(2600), parent.width * look.control.share)
        height: look.thick
        name: "bar-" + (1 + look.kind)
        rim: Ui.sp(8)
        tip: Ui.sp(42)
        ink: look.failed ? look.pal.primary : look.pal.text
        run: look.come
        Behavior on width { enabled: look.control.stage === "running" || look.control.marked; NumberAnimation { duration: Theme.dur(300); easing.type: Easing.OutCubic } }
    }
    Tinted {
        visible: look.failed
        x: parent.width * look.control.share - Ui.sp(4)
        anchors.verticalCenter: parent.verticalCenter
        width: Ui.sp(29)
        height: width
        source: "qrc:/App/resources/themes/ink/blot-1.webp"
        ink: look.pal.primary
    }
}

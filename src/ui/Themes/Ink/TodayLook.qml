pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property real share: control.share
    property real shown: share
    Behavior on shown { enabled: look.share >= 0; NumberAnimation { duration: Theme.dur(900); easing.type: Easing.InOutQuad } }
    // moments on the stage's clock, 0 for never and below it for long ago
    property real leapt: 0
    property real fled: 0
    property real since: 99
    property real level: 690
    NumberAnimation { id: opening; target: look; property: "since"; from: 0; to: 1; duration: Theme.dur(1000); onFinished: look.since = 99 }
    onVisibleChanged: if (visible) { opening.restart(); fled = share >= 1 ? -1 : 0 }
    onShareChanged: if (share < 1) fled = 0; else if (fled === 0) leave.restart()
    onShownChanged: if (!falls.running) falls.repaint()
    Timer { id: leave; interval: 900; onTriggered: if (look.share >= 1) look.fled = falls.time }
    InkEyes { id: eyes; owner: look }
    Connections {
        target: App.downloads
        enabled: look.visible
        function onDownloadFinished() { look.leapt = falls.time }
    }
    Stage {
        id: falls
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: Ui.sp(268)
        folder: "ink"
        fps: 40
        running: visible && look.visible && Theme.alive && !Theme.reduceMotion
        still: 2
        onPaint: t => {
            const c = Scenes.canvas(falls, t, Theme.night, App.settings.uiScale, look.since, eyes)
            const away = look.fled < 0 ? 99 : look.fled > 0 ? t - look.fled : -1
            Scenes.waterfall(c, look.share < 0 ? -1 : Math.min(1, look.shown), look.leapt > 0 && falls.running ? t - look.leapt : 9, away)
            if (look.share >= 0) look.level = Scenes.climb(c, look.shown)
        }
        Connections {
            target: Theme
            function onNightChanged() { falls.repaint() }
        }
    }
    // a sweep of paper, or the falls would run through the words
    InkStroke {
        visible: words.visible
        x: words.x - Ui.sp(10)
        y: words.y - Ui.sp(4)
        width: words.width + Ui.sp(20)
        height: words.height + Ui.sp(12)
        name: "full"
        rim: Ui.sp(12)
        ink: look.pal.paper
        opacity: 0.9
    }
    Column {
        id: words
        visible: look.share >= 0
        x: falls.x + Ui.sp(6)
        y: Math.max(Ui.sp(214), Math.min(falls.height - Ui.sp(210), Ui.sp(look.level + 34)))
        width: Ui.sp(108)
        component Word: Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            color: look.pal.text
            style: Text.Outline
            styleColor: Qt.alpha(look.pal.paper, 0.85)
        }
        Word { text: look.control.percent; font.pixelSize: Ui.tp(36); fontSizeMode: Text.HorizontalFit; minimumPixelSize: Ui.tp(20) }
        Word { text: look.control.caption; font.pixelSize: Ui.tp(Theme.metadataSize); lineHeight: 0.9; wrapMode: Text.Wrap }
    }
}

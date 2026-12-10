pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property SideBar control
    property int seen: 0
    property int day: 0
    function count() {
        const now = new Date(Ui.now)
        day = now.getDate()
        seen = App.keepsakes.span(now, now).episodes ?? 0
        if (seen >= 8) Secrets.find("w-tide")
    }
    Component.onCompleted: { count(); (Theme.look as WaveTheme)?.countPearls() }
    Connections { target: App.library; function onWatchTimeChanged() { look.count() } }
    Connections { target: Ui; function onNowChanged() { if (new Date(Ui.now).getDate() !== look.day) look.count() } }
    // six episodes bring it halfway up
    property real tide: seen > 0 ? 0.74 * (1 - Math.exp(-seen / 5.5)) : 0
    Slosh { id: surge; drawn: false; peak: 0.42; here: look.visible }
    readonly property real stand: look.height * (look.tide + surge.up)
    Behavior on tide { NumberAnimation { duration: 5000; easing.type: Easing.InOutSine } } // uilint: ok a tide

    Rectangle { anchors.fill: parent; color: "#10294a" }
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: look.stand > 0 ? look.stand + Ui.sp(10) : 0
        gradient: Gradient {
            GradientStop { position: 0; color: "#1e4970" }
            GradientStop { position: 1; color: "#123052" }
        }
    }
    Stage {
        id: surf
        width: Ui.sp(200)
        height: Ui.sp(200) + look.stand
        anchors.bottom: parent.bottom
        folder: "wave"
        running: visible && Theme.alive && !Theme.reduceMotion
        fps: 20
        still: 3.2
        onPaint: t => Scenes.side(surf, t + surge.up * Math.sin(t * 4), App.settings.uiScale, look.stand + surge.up * Math.sin(t * 3) * Ui.sp(60))
        Connections { target: look; function onStandChanged() { surf.repaint() } }
    }
    Row {
        anchors { bottom: parent.bottom; bottomMargin: Ui.sp(4) }
        x: (look.control.rail - width) / 2
        spacing: -Ui.sp(1)
        Repeater {
            model: Math.min(6, (Theme.look as WaveTheme)?.pearls ?? 0)
            Pearl { required property int index; width: Ui.sp(8); y: index % 2 ? 0 : -Ui.sp(2) }
        }
        HoverHandler { id: over }
        AppToolTip { visible: over.hovered; readonly property int n: (Theme.look as WaveTheme)?.pearls ?? 0; text: n === 1 ? qsTr("A pearl") : qsTr("%1 pearls").arg(n) }
    }
    Rectangle { anchors.right: parent.right; width: 1.5; height: parent.height; color: "#14233b" }
}

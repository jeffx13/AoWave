pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property EpisodeTile control
    readonly property bool dark: Theme.night
    Rectangle {
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: Ui.sp(11); bottomMargin: Ui.sp(6) }
        width: Math.max(height, words.implicitWidth + Ui.sp(13))
        height: Ui.sp(26)
        radius: height / 2
        color: "#fffdf6"
        ScrapShade { z: -1; anchors.fill: parent; radius: height / 2; dark: true; fall: [1, 2, 1, 3] }
        Row {
            id: words
            anchors.centerIn: parent
            spacing: Ui.sp(5)
            Text {
                visible: text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: look.control.tag
                color: "#352c24"
                font.pixelSize: Ui.tp(15)
            }
            AppIcon { visible: look.control.tag === ""; anchors.verticalCenter: parent.verticalCenter; name: look.control.icon; size: Ui.sp(14); color: "#352c24" }
            AppIcon {
                visible: look.control.onDisk > 0
                anchors.verticalCenter: parent.verticalCenter
                name: look.control.diskIcon
                size: Ui.sp(14)
                color: look.control.onDisk === 2 ? "#2a6b46" : "#b5321d"
            }
        }
    }
    // a picture that lies askew has steps at its edges, which the paper covers
    Rectangle {
        anchors { fill: parent; margins: Ui.sp(6) - 1.5; bottomMargin: -1.5 }
        color: "transparent"
        antialiasing: true
        border { width: 2; color: Scenes.inks(look.dark).print }
    }
    Skinned {
        x: parent.width - Ui.sp(33)
        y: parent.height + Ui.sp(7)
        width: Ui.sp(27)
        height: width
        visible: look.control.seen
        part: "Seen"
        control: look.control
    }
    // pulled out of the episode that is done, and slid into the next once its stamp is down
    readonly property bool marked: control.now
    onMarkedChanged: marked ? Qt.callLater(follow) : Scenes.kept.ribbon = { at: Date.now(), place: home.mapToItem(null, 0, 0) }
    function follow() {
        const last = Scenes.kept.ribbon
        Scenes.kept.ribbon = null
        if (!marked || !last || Date.now() - last.at > 400 || Theme.reduceMotion) return
        const here = home.mapToItem(null, 0, 0)
        home.off = Qt.point(last.place.x - here.x, last.place.y - here.y)
        home.k = 0
        if (visible) fly(0)
    }
    function fly(ms) {
        until.duration = Theme.dur(ms + 300)
        flight.restart()
    }
    onVisibleChanged: if (visible && home.k === 0) fly(Theme.look.turn)
    Item {
        id: home
        property point off
        property real k: 1
        readonly property real over: 1 - Scenes.clamp((k - 0.3) / 0.4)
        x: parent.width - Ui.sp(6)
        y: -Ui.sp(9)
        ScrapRibbon { visible: look.marked; x: home.off.x * home.over; y: home.off.y * home.over - Ui.sp(34) * Math.min(1, home.k / 0.3, (1 - home.k) / 0.3); width: Ui.sp(14); height: Ui.sp(47) }
        SequentialAnimation {
            id: flight
            PauseAnimation { id: until }
            NumberAnimation { target: home; property: "k"; from: 0; to: 1; duration: Theme.dur(380); easing.type: Easing.InOutCubic }
        }
        Binding { target: look.control.parent; property: "z"; value: 5; when: home.k < 1 && look.control.parent !== null }
    }
    Loader {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Ui.sp(6); rightMargin: Ui.sp(6); bottomMargin: -Ui.sp(8) }
        height: Ui.sp(12)
        active: look.control.progress >= 0
        sourceComponent: ProgressLine { onPicture: true; progress: look.control.progress }
    }
}

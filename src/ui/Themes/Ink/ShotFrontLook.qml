pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property EpisodeTile control
    readonly property int kind: Scenes.pick(control.tag, 2)
    property real landed: 1
    function arrive() { if (control.seen && Scenes.fresh()) landing.restart() }
    onVisibleChanged: if (visible) Qt.callLater(arrive)
    Component.onCompleted: Qt.callLater(arrive)
    SequentialAnimation {
        id: landing
        PropertyAction { target: look; property: "landed"; value: 0 }
        PauseAnimation { duration: Theme.dur(200 + 45 * (Number(look.control.tag.replace(/\D/g, "")) % 12)) }
        NumberAnimation { target: look; property: "landed"; to: 1; duration: Theme.dur(120) }
    }
    InkStroke { visible: look.control.seen; anchors.fill: parent; name: "cover"; rim: Ui.sp(24); ink: Qt.alpha(look.pal.paper, 0.14) }
    Item {
        anchors { left: parent.left; bottom: parent.bottom; margins: Ui.sp(7) }
        width: Math.max(Ui.sp(30), words.implicitWidth + Ui.sp(12))
        height: Ui.sp(28)
        InkStroke {
            anchors.fill: parent
            rotation: look.kind ? -2 : 0
            name: "square-" + (1 + look.kind)
            rim: Ui.sp(5)
            ink: look.control.now ? look.pal.primary : "#111317"
        }
        Row {
            id: words
            anchors.centerIn: parent
            spacing: Ui.sp(5)
            Text { visible: text !== ""; anchors.verticalCenter: parent.verticalCenter; text: look.control.tag; color: "#ffffff"; font.pixelSize: Ui.tp(16) }
            AppIcon { visible: look.control.tag === ""; anchors.verticalCenter: parent.verticalCenter; name: look.control.icon; size: Ui.sp(14); color: "#ffffff" }
            AppIcon {
                visible: look.control.onDisk > 0
                anchors.verticalCenter: parent.verticalCenter
                name: look.control.diskIcon
                size: Ui.sp(14)
                color: look.control.now ? "#ffffff" : look.control.onDisk === 2 ? "#9fc7a6" : "#ee8a75"
            }
        }
    }
    Loader {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Ui.sp(3); rightMargin: Ui.sp(3) }
        height: Ui.sp(12)
        active: look.control.progress >= 0
        sourceComponent: Item {
            Tinted { y: Ui.sp(4); width: parent.width; height: Ui.sp(6); source: "qrc:/App/resources/themes/ink/hair.webp"; ink: "#d9ffffff" }
            InkStroke {
                width: Math.max(Ui.sp(26), parent.width * look.control.progress)
                height: parent.height
                name: "bar-1"
                rim: Ui.sp(8)
                tip: Ui.sp(42)
                ink: "#15171c"
            }
        }
    }
    Loader {
        anchors { fill: parent; margins: Ui.sp(2) }
        active: look.control.seen && look.control.stamp < 0.92
        sourceComponent: Item {
            clip: true
            InkStroke {
                id: wipe
                readonly property real gone: 1 - Math.pow(1 - Math.min(1, look.control.stamp / 0.92), 1.5)
                x: (-2.58 + 4.07 * gone) * parent.width
                y: -parent.height * 0.08
                width: parent.width * 2.2
                height: parent.height * 1.16
                name: "stroke-4"
                ink: "#121419"
                transform: Scale { origin.x: wipe.width / 2; xScale: -1 }
            }
        }
    }
    Loader {
        anchors { right: parent.right; top: parent.top; margins: Ui.sp(7) }
        active: look.control.seen
        readonly property var set: Scenes.stamped(look.landed < 1 ? look.landed : (look.control.stamp - 0.53) / 0.47)
        scale: set[0]
        opacity: set[1]
        sourceComponent: Item {
            implicitWidth: Ui.sp(27)
            implicitHeight: width
            Tinted { anchors.fill: parent; rotation: -3; source: "qrc:/App/resources/themes/ink/square-2.webp"; ink: look.pal.primary }
            Tinted { anchors.centerIn: parent; width: Ui.sp(18); height: width; source: "qrc:/App/resources/themes/ink/tick.svg"; ink: "#ffffff" }
        }
    }
    InkStroke {
        visible: look.control.now
        anchors { fill: parent; leftMargin: -Ui.sp(9); rightMargin: -Ui.sp(9); topMargin: -Ui.sp(8); bottomMargin: -Ui.sp(8) }
        name: "box-2"
        rim: Ui.sp(26)
        ink: look.pal.primary
    }
}

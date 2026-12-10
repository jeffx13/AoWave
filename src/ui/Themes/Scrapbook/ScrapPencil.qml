import QtQuick
import App

Item {
    id: desk
    property bool running: false
    property int which: 0
    property bool dark: Theme.night
    property real pace: 1
    property real t: 0
    property real long: Ui.sp(236)
    // seconds a drawing takes, and how long it stays
    readonly property real done: 3.2
    readonly property real stays: 1.2
    readonly property real far: Math.min(1.08, t / done * 1.08)

    FrameAnimation {
        running: desk.running && desk.visible && !Theme.reduceMotion
        onTriggered: {
            desk.t += Math.min(0.05, frameTime) * desk.pace
            if (desk.t < desk.done + desk.stays) return
            desk.t = 0
            desk.which = (desk.which + 1) % 3
        }
    }
    Picture {
        id: bird
        source: "qrc:/App/resources/themes/scrapbook/drawn-" + desk.which + ".webp"
        visible: false
        mipmap: true
    }
    ShaderEffect {
        id: paper
        readonly property real t: Theme.reduceMotion ? 2 : desk.far
        readonly property color ink: desk.dark ? "#efe3cf" : "#443a31"
        property var source: bird
        readonly property real fit: Math.min(desk.width / Math.max(1, bird.implicitWidth), desk.height / Math.max(1, bird.implicitHeight))
        anchors.centerIn: parent
        width: bird.implicitWidth * fit
        height: bird.implicitHeight * fit
        opacity: Theme.reduceMotion ? 1 : 1 - Math.max(0, Math.min(1, (desk.t - desk.done - desk.stays + 0.3) / 0.3))
        fragmentShader: "qrc:/App/src/ui/shaders/scrapbook_draw.frag.qsb"
    }
    Item {
        id: pencil
        readonly property bool drawing: desk.t < desk.done
        readonly property real lift: drawing ? 0 : 1
        x: paper.x + Math.min(1, desk.far) * paper.width + (drawing ? 0 : Ui.sp(14))
        y: paper.y + paper.height * (0.55 + (drawing ? 0.36 * Math.sin(desk.t * 8.3) : 0.3)) - height / 2
        width: desk.long
        height: width * 0.0528
        transformOrigin: Item.Left
        rotation: -38 + (drawing ? Math.sin(desk.t * 19) * 3 : 0)
        ScrapPic {
            x: Ui.sp(3) + pencil.lift * Ui.sp(4)
            y: Ui.sp(5) + pencil.lift * Ui.sp(9)
            width: parent.width
            height: parent.height
            name: "pencil"
            wash: "#000000"
            opacity: 0.2
        }
        ScrapPic {
            width: parent.width
            height: parent.height
            name: "pencil"
            dim: "tack"
        }
    }
}

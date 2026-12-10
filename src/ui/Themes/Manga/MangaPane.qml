import QtQuick
import App

Item {
    id: pane

    property url source
    // cut is the shape of the crop round a face, zoom 0 closest; with none, the whole picture
    property size cut: Qt.size(0, 0)
    property real zoom: 1
    property int wide: 512
    property int decodeWidth: 0
    property bool pencil: false
    // the control's own picture lies under it already
    property bool over: false
    // its colours only show under the pointer, and nothing before the pencil is there
    property bool waits: false
    property bool blank: false
    property bool hovered: false
    property point a: Qt.point(0, 0)
    property point b: Qt.point(width, 0)
    property point c: Qt.point(width, height)
    property point d: Qt.point(0, height)
    property real rim: 0
    property color edge: Theme.pal.key
    property color still: Theme.night ? "#ebe3d5" : "#fffdf8"
    property real light: Theme.night ? 0.92 : 1
    property real pitch: 3.1
    // of a picture too tall for the panel, which part shows, 0 its top and 1 its foot
    property real crop: 0.3
    readonly property bool ready: main.status === Image.Ready
    readonly property bool gone: main.status === Image.Error || String(source) === ""
    readonly property Image main: print_
    readonly property bool cutting: cut.width > 0
    function asked(way, high) {
        return "image://ink/" + way + "/" + (cutting ? cut.width : wide) + "x" + high + "/" + zoom + "/" + encodeURIComponent(String(source))
    }
    // the whole picture in lines
    readonly property url drawing: ready ? asked("draw", Math.round(wide * main.implicitHeight / Math.max(1, main.implicitWidth))) : ""
    readonly property bool sketched: lines_.status === Image.Ready
    property real there: !over && print_.status === Image.Ready && !(waits && !sketched) ? 1 : 0
    Behavior on there { NumberAnimation { duration: Theme.dur(140) } }

    property real run: hovered && Theme.alive && (over || print_.status === Image.Ready) ? 1 : 0
    Behavior on run {
        NumberAnimation {
            duration: Theme.dur(pane.hovered ? 280 : 200)
            easing { type: Easing.BezierSpline; bezierCurve: pane.hovered ? [0.15, 0.7, 0.3, 1, 1, 1] : [0.42, 0, 1, 1, 1, 1] }
        }
    }
    HoverHandler { id: pointer }

    Picture {
        id: print_
        visible: false
        source: pane.cutting && String(pane.source) !== "" ? pane.asked("cut", pane.cut.height) : pane.source
        sourceSize.width: pane.decodeWidth
        asynchronous: true
    }
    Picture {
        id: lines_
        visible: false
        source: !pane.pencil || String(pane.source) === "" ? "" : pane.cutting ? pane.asked("draw", pane.cut.height) : pane.drawing
        asynchronous: true
    }
    Picture { id: splat; visible: false; source: pane.pencil || pane.blank ? "qrc:/App/resources/themes/manga/splat.webp" : ""; asynchronous: true }

    ShaderEffect {
        readonly property Image colour: print_
        readonly property Image ink: lines_
        readonly property Image splash: splat
        readonly property size area: Qt.size(pane.width, pane.height)
        readonly property point a: pane.a
        readonly property point b: pane.b
        readonly property point c: pane.c
        readonly property point d: pane.d
        readonly property real rim: pane.rim
        readonly property color edge: pane.edge
        readonly property color still: pane.still
        readonly property real wide: pane.ready && pane.height > 0 ? pane.main.implicitHeight / pane.main.implicitWidth * pane.width / pane.height : 1
        readonly property vector4d part: Qt.vector4d(Math.max(0, 1 - wide) / 2, 0, 0, 0)
                                             .plus(Qt.vector4d(0, Math.max(0, 1 - 1 / wide) * (pane.cutting ? 0.5 : pane.crop), Math.min(1, wide), Math.min(1, 1 / wide)))
        readonly property vector4d flood: Qt.vector4d(pointer.point.position.x, pointer.point.position.y,
                                                      pane.run * Math.hypot(Math.max(pointer.point.position.x, width - pointer.point.position.x),
                                                                            Math.max(pointer.point.position.y, height - pointer.point.position.y)) / 0.56, pane.light)
        readonly property real pitch: pane.pitch * Ui.uiScale
        readonly property real pencil: pane.pencil && pane.sketched ? 1 : 0
        readonly property real coloured: pane.there
        readonly property real blank: pane.blank ? 1 : 0
        anchors { fill: parent; margins: -2 }
        fragmentShader: "qrc:/App/src/ui/shaders/manga_pane.frag.qsb"
    }
}

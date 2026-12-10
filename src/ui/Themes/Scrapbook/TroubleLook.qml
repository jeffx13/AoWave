pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool dark: overlay || Theme.night
    readonly property real big: control.wide ? 1 : 0.56
    readonly property bool pictured: String(control.cover) !== ""
    frame: control.wide ? sheet : note
    SlipFrame { id: sheet; place: "corner"; cross: true; mends: 420; width: 676; left: look.pictured ? 130 : 44; top: 34; right: 24; bottom: 22 }
    SlipFrame { id: note; place: "corner"; cross: true; mends: 420; width: Math.max(352, left + 10 + look.control.tools); left: look.pictured ? 86 : 26; top: 10; right: 10; bottom: 9; small: true; apart: 8; folds: 6000 }
    ScrapShade { anchors { fill: parent; margins: Ui.sp(5); topMargin: Ui.sp(14) } dark: look.dark; fall: [1, 2, 8, 28] }
    ScrapPic {
        // the torn sides of its picture are partly see-through
        anchors { fill: parent; topMargin: -Ui.sp(17); rightMargin: -Ui.sp(24) }
        name: "sheet"
        dim: "slate"
        dark: look.dark
        halo: look.dark ? 0.6 : 0
        rim: Qt.vector4d(50, 34, 50, 34)
        cut: Qt.vector4d(0.0758, 0.1717, 0.0758, 0.1717)
    }
    ScrapPoster {
        visible: look.pictured
        x: Ui.sp(look.control.wide ? 24 : 14)
        y: Ui.sp(look.control.wide ? 38 : 16)
        width: Ui.sp(84) * look.big
        height: Ui.sp(108) * look.big
        rim: Ui.sp(3)
        decodeWidth: 180
        source: look.control.cover
    }
}

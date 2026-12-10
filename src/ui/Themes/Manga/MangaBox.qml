import QtQuick
import App

Item {
    id: box
    property color fill: Theme.pal.card
    property color key: Theme.pal.key
    property bool snug: false
    property bool ruled: true
    readonly property real size: Ui.sp(14) / 40
    readonly property real out: Ui.sp(7)
    property real off: snug ? 0 : 2
    Behavior on off { NumberAnimation { duration: Theme.dur(80) } }
    Rectangle { x: box.off; y: box.off; width: box.width; height: box.height; color: box.fill }
    BorderImage {
        visible: box.ruled
        x: -box.out
        y: -box.out
        width: (box.width + 2 * box.out) / box.size
        height: (box.height + 2 * box.out) / box.size
        scale: box.size
        transformOrigin: Item.TopLeft
        source: "qrc:/App/resources/themes/manga/" + (box.key.hslLightness > 0.5 ? "frame-light.webp" : "frame.webp")
        border { left: 40; top: 40; right: 40; bottom: 40 }
    }
}

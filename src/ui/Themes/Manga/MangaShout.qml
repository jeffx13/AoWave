import QtQuick
import QtQuick.Shapes
import App

Item {
    id: shout
    property color fill: Theme.pal.raised
    property color line: Theme.pal.key
    // its spikes in hundredths of its width and height
    readonly property var spikes: [0, 16, 5, 13, 4, 2, 12, 8, 18, 0, 24, 7, 33, 1, 40, 7, 49, 0, 56, 7, 66, 1, 73, 7, 82, 0, 88, 8, 97, 3, 95, 14, 100, 22, 96, 34,
        100, 46, 96, 58, 100, 71, 96, 80, 99, 95, 90, 92, 84, 100, 75, 93, 66, 99, 58, 93, 49, 100, 41, 93, 31, 99, 24, 93, 15, 100, 10, 92, 2, 97, 4, 84, 0, 74, 4, 62, 0, 48, 4, 36]
    function outline(dx, dy) {
        const w = width - 2 * dx, h = height - 2 * dy, all = []
        for (let i = 0; i <= spikes.length; i += 2) all.push(Qt.point(dx + w * spikes[i % spikes.length] / 100, dy + h * spikes[(i + 1) % spikes.length] / 100))
        return all
    }
    Shape {
        anchors.fill: parent
        layer.enabled: true
        layer.samples: 4
        ShapePath {
            strokeWidth: -1
            fillColor: shout.line
            PathPolyline { path: shout.outline(0, 0) }
        }
        ShapePath {
            strokeWidth: -1
            fillColor: shout.fill
            PathPolyline { path: shout.outline(Ui.sp(7), Ui.sp(6)) }
        }
    }
}

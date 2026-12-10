import QtQuick
import QtQuick.Shapes
import App

Shape {
    id: frame
    property color pencil: Theme.textMuted
    property real thick: 1.5
    layer.enabled: true
    layer.samples: 4
    ShapePath {
        strokeColor: frame.pencil
        strokeWidth: frame.thick
        fillColor: "transparent"
        strokeStyle: ShapePath.DashLine
        dashPattern: [4, 3]
        PathRectangle { x: frame.thick / 2; y: x; width: frame.width - frame.thick; height: frame.height - frame.thick }
    }
}

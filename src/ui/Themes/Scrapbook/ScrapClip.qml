import QtQuick
import QtQuick.Shapes
import App

Item {
    id: clip_
    width: Ui.sp(15)
    height: Ui.sp(44)
    readonly property string wire: "M20 26V66C20 78 9 78 9 66V16C9 3 26 3 26 16V72C26 90 3 90 3 72V28"
    Shape {
        width: 32
        height: 92
        layer.enabled: true
        layer.samples: 4
        transform: Scale { xScale: clip_.width / 30; yScale: clip_.height / 88 }
        ShapePath { strokeWidth: 4; strokeColor: "#45000000"; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathSvg { path: "M24.5 26V72C24.5 90 6.5 90 6.5 72V18C6.5 1 28.5 1 28.5 18" } }
        ShapePath { strokeWidth: 3.6; strokeColor: Theme.night ? "#8d6d30" : "#a8823a"; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathSvg { path: clip_.wire } }
        ShapePath { strokeWidth: 1.2; strokeColor: Theme.night ? "#cdb374" : "#f1d58c"; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathSvg { path: clip_.wire } }
    }
}

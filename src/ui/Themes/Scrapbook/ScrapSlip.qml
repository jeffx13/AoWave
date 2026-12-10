import QtQuick
import App

Item {
    id: slip
    property bool dark: Theme.night
    property string dim: "card"
    ScrapShade { anchors { fill: parent; margins: Ui.sp(5) } dark: slip.dark; fall: [1, 3, 4, 12]; spread: 2 }
    ScrapPic {
        anchors.fill: parent
        name: "slip"
        dim: slip.dark ? slip.dim : "slip"
        dark: slip.dark
        halo: slip.dark ? 0.35 : 0
        rim: Qt.vector4d(11, 16, 16, 9)
        cut: Qt.vector4d(0.0273, 0.2157, 0.04, 0.1275)
    }
}

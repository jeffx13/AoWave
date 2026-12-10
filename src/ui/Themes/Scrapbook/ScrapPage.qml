import QtQuick
import App

// the album's page, darker where it goes into the spine
Item {
    ScrapPic { anchors.fill: parent; name: Theme.night ? "black" : "paper"; lap: Qt.size(Ui.sp(720), Ui.sp(720)) }
    Rectangle {
        width: Ui.sp(24)
        height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#38000000" }
            GradientStop { position: 1; color: "#00000000" }
        }
    }
}

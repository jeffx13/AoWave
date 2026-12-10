pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property CoverImage control
    Rectangle {
        visible: !look.control.loading
        anchors.fill: parent
        color: "#ece2cd"
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#14000000" }
                GradientStop { position: 0.6; color: "#00000000" }
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: look.control.loading
        sourceComponent: ScrapHatch { place: Math.max(0, look.mapToItem(null, 0, 0).x / Ui.sp(170)); ink: Theme.night ? "#57f4ead9" : "#57352c24" }
    }
}

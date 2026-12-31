pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property CoverImage control
    Picture {
        anchors.fill: parent
        visible: !sea.active
        source: visible ? "qrc:/App/resources/themes/wave/seigaiha.svg" : ""
        fillMode: Image.Tile
    }
    Loader {
        id: sea
        anchors.fill: parent
        active: look.control.loading || look.control.ready
        sourceComponent: Tide { place: Math.max(0, look.mapToItem(null, 0, 0).x / Ui.sp(160)) }
    }
}

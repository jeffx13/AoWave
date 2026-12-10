pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control

    Loader {
        anchors.fill: parent
        sourceComponent: look.control.secret === "i-parade" ? frolic : dragon
    }
    Component { id: dragon; InkDragon { onDone: look.control.end() } }
    Component { id: frolic; InkFrolic { onDone: look.control.end() } }
}

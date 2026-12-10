import QtQuick
import QtQuick.Controls.impl

// a tinted image, which draws with the rest where a shader per icon drew alone
Item {
    id: root
    property string name: ""
    property color color: Theme.textSecondary
    property int size: 20
    implicitWidth: size
    implicitHeight: size

    IconImage {
        anchors.fill: parent
        source: root.name ? "qrc:/App/resources/icons/" + root.name + ".svg" : ""
        sourceSize: Qt.size(root.size * 2, root.size * 2)
        fillMode: Image.PreserveAspectFit
        color: root.color
    }
}

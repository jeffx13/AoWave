import QtQuick
import App

Item {
    Rectangle {
        x: 1; y: 1; width: parent.width - 2; height: parent.height - 2
        color: Theme.night ? "#9c8152" : "#d3ae6c"
        border { width: 1; color: Theme.night ? "#5a4526" : "#8a6832" }
    }
    Picture {
        anchors.fill: parent
        source: "qrc:/App/resources/themes/ink/stem-4.webp"
        sourceClipRect: Qt.rect(6, 112, 46, 90)
        mipmap: true
        opacity: 0.45
    }
    Tinted { width: parent.width; height: parent.width * 2.6; source: "qrc:/App/resources/themes/ink/square-1.webp"; ink: Theme.pal.primary }
    Tinted { x: -width * 0.06; y: -height / 2; width: parent.width * 1.12; height: width * 0.4; source: "qrc:/App/resources/themes/ink/joint-3.webp"; ink: "#17171a" }
}

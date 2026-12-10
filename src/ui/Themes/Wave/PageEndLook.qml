import QtQuick
import App

Skin {
    required property Item control
    implicitHeight: Ui.sp(193)
    Tinted { anchors.fill: parent; source: "qrc:/App/resources/themes/wave/shore.webp"; ink: Theme.night ? "#5f93b0" : "#1f4a78"; opacity: 0.55 }
}

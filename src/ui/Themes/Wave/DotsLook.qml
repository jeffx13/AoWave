import QtQuick

Skin {
    id: look
    required property Item control
    readonly property bool dark: look.overlay || Theme.night
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: look.overlay ? "#b30e1c31" : look.dark ? "#eb162843" : "#ebfbf4e2"
        border { width: 1.5; color: look.overlay ? "#99f3e7cb" : look.dark ? "#d9cba6" : "#14233b" }
    }
}

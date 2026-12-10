import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property string name: control["name"] ?? control["modelData"] ?? ""
    readonly property real cell: control["cell"] ?? Ui.sp(62)
    Rectangle { anchors { fill: parent; margins: -2 } antialiasing: true; color: look.pal.key }
    Rectangle { anchors.fill: parent; antialiasing: true; color: look.pal.card }
    Rectangle {
        width: look.cell
        height: parent.height
        antialiasing: true
        color: ({ Trakt: "#ffffff", Kitsu: "#ffffff", Simkl: "#ffffff", MyAnimeList: "#2e51a2", Bangumi: "#f09199" })[look.name] ?? "#152232"
        Rectangle { anchors.right: parent.right; width: 2; height: parent.height; color: look.pal.key }
    }
}

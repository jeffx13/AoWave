import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool grouped: {
        for (let at = control.parent; at; at = at.parent) if (at.categories !== undefined) return true
        return false
    }
    Rectangle { visible: !look.grouped; y: Math.round(parent.height / 2); width: parent.width; height: 1.5; color: Scenes.inks(Theme.night).rule }
}

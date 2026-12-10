pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property var inks: Scenes.inks(Theme.night)
    property int place: 0
    function find() {
        const all = (control?.parent?.children ?? [])
        let n = 0
        for (let i = 0; i < all.length && all[i] !== control; ++i) if (all[i].settingsCard === true && all[i].visible && !all[i].plain) ++n
        place = n
    }
    readonly property int held: (place + Scenes.pages.indexOf(control.category)) % 5
    Component.onCompleted: find()
    Connections {
        target: look.control
        function onVisibleChanged() { Qt.callLater(look.find) }
        function onYChanged() { Qt.callLater(look.find) }
    }
    ScrapPaper { anchors.fill: parent; color: look.inks.slip; fall: [1, 2, 4, 8]; rotation: [-0.1, 0.12, 0][look.place % 3] }
    Rectangle {
        readonly property var heading: look.control.column.children[0] ?? null
        visible: heading !== null && heading.visible && heading.items !== undefined
        y: look.control.column.y + (heading?.y ?? 0) + (heading?.height ?? 0) + Ui.sp(3)
        width: parent.width
        height: 2
        color: look.inks.redRule
    }
    ScrapCorners { visible: look.held === 1; anchors.fill: parent; size: Ui.sp(26); out: Ui.sp(5) }
    ScrapClip { visible: look.held === 3; x: parent.width - Ui.sp(45); y: -Ui.sp(15); rotation: 5 }
}

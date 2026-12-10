pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property SideBar control
    inset: Ui.sp(13)
    readonly property real from: control.itemHeight * 6 + Ui.sp(8)
    readonly property real room_: height - from - control.itemHeight * 3 - Ui.sp(10)
    Rectangle {
        anchors.fill: parent
        color: Theme.night ? "#0e0b0c" : "#1b1718"
        Rectangle { visible: Theme.night; anchors.right: parent.right; width: 2; height: parent.height; color: "#f7f1e6" }
    }
    Column {
        y: look.from + (look.room_ - height) / 2
        width: look.control.rail
        Item {
            id: dancer
            visible: look.room_ > Ui.sp(120)
            x: (parent.width - width) / 2
            width: Ui.sp(54)
            height: Ui.sp(72)
            clip: true
            property int turned: 0
            property real opened: 0
            readonly property int pose: ((4 + Math.floor(Ui.scrolled / Ui.sp(38)) + turned + Math.floor(opened) % 9) % 20 + 20) % 20
            NumberAnimation { id: opening; target: dancer; property: "opened"; from: 0; to: 9; duration: 620 } // uilint: ok started only with motion on
            Connections { target: Ui; enabled: Theme.alive && !Theme.reduceMotion && dancer.visible; function onPageChanged() { opening.restart() } }
            Timer { interval: 110; repeat: true; running: over.hovered && Theme.alive && !Theme.reduceMotion; onTriggered: ++dancer.turned }
            HoverHandler { id: over }
            Picture {
                x: -dancer.pose * dancer.width
                width: dancer.width * 20
                height: dancer.height
                source: "qrc:/App/resources/themes/manga/dancer.webp"
                asynchronous: true
                mipmap: true
            }
        }
    }
}

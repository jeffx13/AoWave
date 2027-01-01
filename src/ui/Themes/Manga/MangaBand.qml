pragma ComponentBehavior: Bound
import QtQuick
import App

Rectangle {
    id: band
    property string sub: "general"
    property Item tool: null
    color: "#e60012"
    clip: true
    onSubChanged: arrive()
    Component.onCompleted: arrive()
    function arrive() { if (Theme.alive && !Theme.reduceMotion) coming.restart() }
    Picture { anchors.fill: parent; source: "qrc:/App/resources/themes/manga/speed.webp"; asynchronous: true; mipmap: true }

    MangaSky { anchors.fill: parent }
    readonly property real wide: Math.min(Ui.sp(470), width - Ui.sp(150) - (tool ? tool.x + tool.width + Ui.sp(28) : Ui.sp(370)))
    readonly property string leaf: "qrc:/App/resources/themes/manga/head-" + sub + ".webp"
    Item {
        id: panels
        visible: band.wide > Ui.sp(band.tool ? 200 : 260)
        x: parent.width - Ui.sp(150) - width
        y: Ui.sp(7)
        width: band.wide
        height: parent.height - Ui.sp(17)
        transform: Translate {
            NumberAnimation on x { id: coming; running: false; from: 420; to: 0; duration: Theme.dur(200); easing { type: Easing.OutBack; overshoot: 0.8 } }
        }
        Repeater {
            model: [[0, 0.62, 0.8], [0.62, 1, -1.4]]
            delegate: Item {
                id: panel
                required property var modelData
                required property int index
                x: modelData[0] * panels.width + (index === 1 ? Ui.sp(9) : 0)
                width: (modelData[1] - modelData[0]) * panels.width - (index === 1 ? Ui.sp(9) : 0)
                height: panels.height
                rotation: modelData[2]
                Rectangle { anchors { fill: parent; margins: -3 } color: "#1b1718"; antialiasing: true }
                Item {
                    anchors.fill: parent
                    clip: true
                    Picture {
                        x: -panel.x
                        width: panels.width
                        height: panels.height
                        source: band.leaf
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        mipmap: true
                    }
                }
            }
        }
    }
    Picture {
        visible: band.sub === "about" && panels.x - width > Ui.sp(260)
        x: panels.x - width - Ui.sp(24)
        anchors.verticalCenter: parent.verticalCenter
        rotation: -4
        width: Ui.sp(190)
        height: width * 212 / 640
        source: visible ? "qrc:/App/resources/themes/manga/logo.webp" : ""
        mipmap: true
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: Theme.pal.key }
}

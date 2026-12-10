pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property PageTop control
    readonly property string scene: control.scene
    readonly property var cutting: Scenes.top(scene, control.sub)
    readonly property bool dark: Theme.night
    // less than the torn strip is high, so that what scrolls goes under its edge
    foot: Ui.sp(47)
    // the words on it go under the strip as well
    steady: true

    ScrapPic {
        readonly property real grown: Math.max(Ui.sp(1000) / 1000, look.width / look.cutting[1])
        readonly property real room: Ui.sp(26)
        width: look.cutting[1] * grown
        height: look.cutting[2] * grown + room
        y: look.control.height + Ui.sp(look.cutting[3]) - height + room
        name: "top-" + look.cutting[0]
        dim: "paper"
        // room below for the shadow of its torn edge
        rim: Qt.vector4d(0, 0, 0, room)
        cut: Qt.vector4d(0, 0, 0, 0.002)
        casts: true
        fall: look.dark ? Qt.vector4d(1, 2, 4, 8) : Qt.vector4d(1, 2, 6, 14)
    }

    ScrapTape {
        x: -Ui.sp(6)
        y: -Ui.sp(5)
        width: look.width + Ui.sp(12)
        height: Ui.sp(17)
        pattern: look.cutting[4]
        body: 0.95
    }

    ScrapWeather { width: look.width; height: look.control.height - Ui.sp(18) }
    ScrapVisits { width: look.width; height: look.control.height; head: look.control }
    ScrapFeast {
        y: Ui.sp(look.control.height < Ui.sp(150) ? 14 : 44)
        seeks: true
        wanted: look.scene !== "details" && !(look.scene === "browse" && !look.control.slim)
    }

    Loader {
        id: row
        active: look.scene === "details" && look.control.staged && (wide.status !== Image.Ready || arrival.running)
        opacity: wide.status === Image.Ready ? 1 - framed.opacity : 1
        // clear of the cover
        x: Ui.sp(232)
        y: Ui.sp(62)
        width: parent.width - x - Ui.sp(34)
        sourceComponent: Item {
            id: prints
            readonly property int count: Math.max(3, Math.min(6, Math.floor(row.width / Ui.sp(118))))
            readonly property real wide: Math.min(Ui.sp(214), row.width / count + Ui.sp(6))
            Repeater {
                model: prints.count
                delegate: ScrapPrint {
                    id: scene
                    required property int index
                    readonly property int leans: index % 6
                    x: index * (row.width - width) / Math.max(1, prints.count - 1)
                    y: Ui.sp([5, 0, 7, 2, 8, 1][leans])
                    width: prints.wide
                    source: look.control.scenes[index] ?? ""
                    rotation: [-2.4, 1.6, -1.2, 2.2, -1.8, 1.4][leans]
                    ScrapTape {
                        x: scene.width * 0.32
                        y: -Ui.sp(11)
                        width: scene.width * 0.36
                        height: Ui.sp(16)
                        rotation: [3, -4, 2, -2, 4, -3][scene.leans]
                        pattern: scene.index % 2 ? "yellow" : "mint"
                    }
                }
            }
        }
    }

    Item {
        id: framed
        visible: look.scene === "details" && wide.status === Image.Ready
        NumberAnimation { id: arrival; target: framed; property: "opacity"; from: 0; to: 1; duration: Theme.dur(180) }
        readonly property real shape: wide.implicitHeight > 0 ? wide.implicitWidth / wide.implicitHeight : 4
        readonly property real from: Ui.sp(232)
        readonly property real free: parent.width - from - Ui.sp(26)
        x: from + Math.round((free - width) / 2)
        y: Ui.sp(60)
        width: Math.round(Math.min(free, (Ui.sp(138) - Ui.sp(14)) * shape + Ui.sp(14)))
        height: Math.round((width - Ui.sp(14)) / shape + Ui.sp(14))
        rotation: -0.35
        ScrapCut { anchors.fill: parent; color: Scenes.inks(look.dark).print; rest: [1, 2, 6, 12] }
        Picture {
            id: wide
            anchors { fill: parent; margins: Ui.sp(7) }
            source: look.scene === "details" ? look.control.picture : ""
            onStatusChanged: if (status === Image.Ready) arrival.restart()
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            antialiasing: true
            sourceSize.width: 2160
        }
        ScrapTape { x: Ui.sp(24); y: -Ui.sp(19); width: Ui.sp(90); height: Ui.sp(22); rotation: -4; pattern: "daisies" }
        ScrapTape { x: parent.width - Ui.sp(114); y: -Ui.sp(19); width: Ui.sp(90); height: Ui.sp(22); rotation: 4; pattern: "cranes" }
    }
}

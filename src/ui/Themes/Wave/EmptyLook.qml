pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import App
import "../scene.js" as Scene
import "scenes.js" as Scenes

Skin {
    id: look
    required property EmptyState control
    readonly property string scene: control.scene
    inset: scene === "library" ? Ui.sp(96) : 0
    foot: scene === "player" ? height * 0.4 : Ui.sp(scene === "found" ? 26 : 20)
    // where the words end, on the painting
    readonly property real low: foot + control.implicitHeight + Ui.sp(6) - land.y

    Loader {
        anchors.fill: parent
        active: look.scene === "player"
        sourceComponent: QingScroll {}
    }

    Stage {
        id: land
        visible: look.scene !== "player"
        y: Ui.sp(({ library: 20, history: 0, downloads: 30, found: 60 })[look.scene] ?? 0)
        width: parent.width
        height: parent.height - y
        folder: "wave"
        running: visible && look.visible && Theme.alive && !Theme.reduceMotion
        still: 2
        onPaint: t => {
            const night = Theme.night, scene = look.scene
            if (scene === "library") Scenes.emptyLibrary(land, t, night, look.low)
            else if (scene === "history") Scenes.emptyHistory(land, t, night, look.low)
            else if (scene === "downloads") Scenes.emptyDownloads(land, t, night, look.low)
            else if (scene === "found") Scenes.nothingFound(land, t, night, look.low)
        }
        Connections {
            target: Theme
            function onNightChanged() { land.repaint() }
        }
        Connections {
            target: look
            function onSceneChanged() { land.repaint() }
            function onLowChanged() { land.repaint() }
        }
        function at(picture, x, y) { void width; void height; return Scene.at(land, picture, Scenes.emptyView(look.scene, look.low))(x, y) }
    }

    Loader {
        active: look.scene === "history" && land.width > 0 && land.height > 0
        sourceComponent: Item {
            id: rings
            readonly property var centre: land.at("fuji", 536, 702)
            readonly property var edge: land.at("fuji", 796, 766)
            x: centre[0]
            y: land.y + centre[1]
            Repeater {
                model: 3
                Shape {
                    id: ring
                    required property int index
                    readonly property real k: !land.running ? 0.35 + 0.3 * index : 0.08 + 0.96 * ((land.time + 7.8 - 2.6 * index) % 7.8 / 7.8)
                    preferredRendererType: Shape.CurveRenderer
                    opacity: k < 0.2 ? (k - 0.08) / 0.12 * 0.9 : 0.9 * (1.04 - k) / 0.84
                    ShapePath {
                        strokeColor: "#dfe9ee"
                        strokeWidth: 1.6
                        fillColor: "transparent"
                        PathAngleArc {
                            radiusX: (rings.edge[0] - rings.centre[0]) * ring.k
                            radiusY: (rings.edge[1] - rings.centre[1]) * ring.k
                            sweepAngle: 360
                        }
                    }
                }
            }
        }
    }

    Loader {
        active: (look.scene === "downloads" || look.scene === "found") && land.width > 0 && land.height > 0
        sourceComponent: Picture {
            id: boat
            readonly property bool lost: look.scene === "found"
            readonly property var place: lost ? land.at("whirlpools", 1458, 556) : land.at("golden-sea", 1000, 105)
            readonly property var reach: lost ? land.at("whirlpools", 1540, 580) : land.at("golden-sea", 1165, 105)
            readonly property real t: land.time
            readonly property real turn: t * 0.85
            readonly property real near: Math.sin(turn)
            source: "qrc:/App/resources/themes/wave/boat.webp"
            width: lost ? Ui.sp(52) : reach[0] - place[0]
            height: width * 127 / 165
            smooth: true
            mipmap: true
            x: lost ? place[0] + Math.cos(turn) * (reach[0] - place[0]) - width / 2 : place[0] - Ui.sp(20) + Ui.sp(65) * Math.sin(t * Math.PI / 34)
            y: land.y + (lost ? place[1] + near * (reach[1] - place[1]) * 1.15 - height * 0.84 + 1.2 * Math.sin(t * 2.3) : place[1] + 1.5 * Math.sin(t * 0.75))
            rotation: lost ? 3 * Math.sin(t * 1.9) : 1.6 * Math.sin(t * 0.75)
            scale: lost ? 0.86 + 0.14 * near : 1
            mirror: lost && near > 0
            transformOrigin: Item.Bottom
            layer.enabled: Theme.night
            layer.effect: MultiEffect { brightness: -0.4; saturation: -0.2 }
        }
    }
}

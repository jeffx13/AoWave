pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property EmptyState control
    readonly property string scene: ["library", "history", "downloads", "player"].includes(control.scene) ? control.scene : "found"
    readonly property bool dark: overlay || Theme.night
    readonly property var inks: Scenes.inks(dark)
    readonly property real k: Math.max(0.5, Math.min(1, (height - Ui.sp(210)) / Ui.sp(({ library: 330, history: 320, downloads: 330, found: 240, player: 500 })[scene])))
    foot: scene === "player" ? height * 0.42 : Ui.sp(({ library: 332, history: 316, downloads: 338, found: 230 })[scene]) * k

    Loader {
        active: look.scene === "player"
        anchors.fill: parent
        sourceComponent: Item {
            id: leaf
            ScrapPic { anchors.fill: parent; name: "black"; dark: true; lap: Qt.size(Ui.sp(720), Ui.sp(720)) }
            Item {
                id: frame
                readonly property real tall: Math.min(leaf.height * 0.66, leaf.width * 0.42)
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -Ui.sp(16)
                width: tall * 16 / 9
                height: tall
                ScrapHatch { anchors { fill: parent; margins: Ui.sp(10) } ink: "#38f4ead9" }
                Shape {
                    anchors.fill: parent
                    layer.enabled: true
                    layer.samples: 4
                    ShapePath {
                        strokeWidth: 1.5
                        strokeColor: "#80f4ead9"
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [6, 5]
                        fillColor: "transparent"
                        PathRectangle { x: 1; y: 1; width: frame.width - 2; height: frame.height - 2 }
                    }
                }
                ScrapCorners { anchors.fill: parent; size: Ui.sp(54); out: Ui.sp(9); dark: true }
                ScrapTape { x: parent.width * 0.44; y: -Ui.sp(12); width: Ui.sp(116); height: Ui.sp(27); rotation: -3; pattern: "asters"; dark: true }
            }
        }
    }

    ScrapFoot {
        visible: look.scene !== "player" || look.height > Ui.sp(560)
        // on under the column beside an empty page too, or it would break off there
        anchors { left: parent.left; bottom: parent.bottom }
        width: Math.max(parent.width, (look.control.parent?.width ?? 0) - look.control.x)
        height: Ui.sp(82)
        paper: ({ found: "browse", player: "history" })[look.scene] ?? look.scene
    }
    ScrapBunch {
        readonly property var way: ({
            library: { aside: 34, foot: 96, held: ["blue", 72, 236, 108, -17], flowers: [["poppy", 270, 88, 6, 9], ["lace", 150, 6, 104, -24], ["larkspur", 236, 40, 54, -6]] },
            downloads: { aside: 48, foot: 100, held: ["yellow", 62, 214, 104, -14], flowers: [["poppy", 268, 60, 6, 6]] },
            history: { aside: 52, foot: 82, held: ["blue", 118, 196, 98, -24], flowers: [["violets", 150, 96, 58, 21], ["pansy", 188, 6, 78, -12]] },
            found: { aside: 40, foot: 92, held: ["garden", 62, 214, 108, 12], flowers: [["lace", 236, 20, 0, -8], ["bluebell", 178, 112, 112, 24]] },
            player: { aside: 34, foot: 96, held: ["pink", 72, 236, 108, -17], flowers: [["poppy", 270, 88, 6, 9], ["lace", 150, 6, 104, -24]] }
        })[look.scene]
        // only where the words in the middle end before it
        visible: x + Ui.sp(way.held[1]) > (look.width + look.control.implicitWidth) / 2 + Ui.sp(40)
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: Ui.sp(way.aside); bottomMargin: Ui.sp(way.foot) }
        flowers: way.flowers
        held: way.held
    }

    Item {
        id: floor
        // placed on a page of 1378 by 900, with the list beginning 200 down in it
        function across(x) { return look.width / 2 + Ui.sp(x - 689) * look.k }
        anchors.fill: parent
        Repeater {
            model: ({
                library: [[118, 0, 24, 34], [176, 62, -72, 28], [1006, 58, 132, 30]],
                downloads: [[150, 0, 28], [171, 14, -41], [140, 30, 80]],
                history: [[164, 0, 0], [184, 16, 0], [152, 28, 0]]
            })[look.scene] ?? []
            delegate: Item {
                id: bit
                required property int index
                required property var modelData
                x: Ui.sp(modelData[0])
                y: look.height - Ui.sp(210 - modelData[1])
                rotation: modelData[2]
                ScrapPic { visible: look.scene === "library"; width: Ui.sp(bit.modelData[3] ?? 30); height: width; name: "corner"; dim: "corner" }
                Rectangle { visible: look.scene === "downloads"; width: Ui.sp(7); height: Ui.sp(15); color: floor.chads[bit.index % 3] }
                Rectangle { visible: look.scene === "history"; width: Ui.sp(10); height: width; radius: width / 2; color: floor.dots[bit.index % 4] }
            }
        }
        readonly property var chads: look.dark ? ["#afa688", "#a97f65", "#a89553"] : ["#f3e6bd", "#eab08c", "#e9cf74"]
        readonly property var dots: look.dark ? ["#a87882", "#67879a", "#a68945", "#7a9582"] : ["#e9a7b4", "#8fbcd6", "#e6bf63", "#a9cfb4"]
    }

    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        transformOrigin: Item.Top
        scale: look.k
        width: Ui.sp(560)
        height: Ui.sp(300)

        Loader {
            active: look.scene === "library"
            anchors.fill: parent
            sourceComponent: Row {
                spacing: Ui.sp(38)
                topPadding: Ui.sp(24)
                Repeater {
                    model: [qsTr("Your first show"), qsTr("the next one"), qsTr("and one more")]
                    delegate: Item {
                        id: slot
                        required property int index
                        required property string modelData
                        width: Ui.sp(161)
                        height: Ui.sp(262)
                        rotation: [-1.2, 0.7, -0.8][index]
                        ScrapCorners { width: parent.width; height: Ui.sp(206); size: Ui.sp(29) }
                        Text {
                            y: Ui.sp(212)
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: slot.modelData
                            elide: Text.ElideRight
                            color: look.pal.text
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                        ScrapStroke { x: Ui.sp(6); y: Ui.sp(236); width: parent.width - 2 * x; height: Ui.sp(9); ink: Qt.alpha(look.pal.text, 0.42) }
                    }
                }
            }
        }
        Loader {
            active: look.scene === "history"
            anchors.fill: parent
            sourceComponent: Item {
                Repeater {
                    model: [["gold", -9, 14, 58], ["blue", 3, 74, 34], ["red", 12, 128, 52]]
                    delegate: ScrapTicket {
                        required property var modelData
                        x: Ui.sp(modelData[2])
                        y: Ui.sp(modelData[3])
                        width: Ui.sp(330)
                        height: Ui.sp(112)
                        rotation: modelData[1]
                        pattern: modelData[0]
                        stub: "?"
                    }
                }
                ScrapTape { x: Ui.sp(188); y: Ui.sp(28); width: Ui.sp(92); height: Ui.sp(23); rotation: -7; pattern: "yellow" }
                Repeater {
                    model: [[-40, 176], [-14, 198], [8, 182], [34, 212], [58, 188], [-26, 224], [94, 206]]
                    delegate: Rectangle {
                        required property int index
                        required property var modelData
                        x: Ui.sp(modelData[0])
                        y: Ui.sp(modelData[1])
                        width: Ui.sp(10)
                        height: width
                        radius: width / 2
                        color: floor.dots[index % 4]
                    }
                }
            }
        }
        Loader {
            active: look.scene === "downloads"
            anchors.fill: parent
            sourceComponent: Item {
                ScrapBlank { x: Ui.sp(50); y: Ui.sp(38); width: Ui.sp(460); height: Ui.sp(210) }
                Repeater {
                    model: [[116, 262, 14], [134, 276, -38], [158, 258, 71], [172, 284, 8], [101, 292, -64], [196, 268, 33], [410, 276, -20], [429, 258, 52]]
                    delegate: Rectangle {
                        required property int index
                        required property var modelData
                        x: Ui.sp(modelData[0])
                        y: Ui.sp(modelData[1])
                        width: Ui.sp(7)
                        height: Ui.sp(15)
                        rotation: modelData[2]
                        color: floor.chads[index % 3]
                    }
                }
                ScrapPic { x: Ui.sp(482); y: Ui.sp(296); width: Ui.sp(200); height: width * 0.0528; transformOrigin: Item.Left; rotation: -27; name: "pencil"; dim: "tack" }
            }
        }
        Loader {
            active: look.scene === "found"
            anchors.fill: parent
            sourceComponent: Item {
                Item {
                    x: Ui.sp(224)
                    y: Ui.sp(8)
                    width: Ui.sp(112)
                    height: Ui.sp(132)
                    rotation: -3
                    ScrapCorners { anchors.fill: parent; size: Ui.sp(27) }
                    Text {
                        anchors.centerIn: parent
                        text: "?"
                        color: look.pal.text
                        opacity: 0.28
                        rotation: 6
                        font.pixelSize: Ui.tp(62)
                    }
                }
                ScrapPic { x: Ui.sp(352); y: Ui.sp(136); width: Ui.sp(170); height: width * 0.0528; transformOrigin: Item.Left; rotation: -18; name: "pencil"; dim: "tack" }
            }
        }
    }

    Loader {
        active: look.scene === "library" && look.control.actionText !== "" && look.k > 0.9
        sourceComponent: Shape {
            id: way
            width: look.width
            height: look.height
            layer.enabled: true
            layer.samples: 4
            layer.effect: ShaderEffect {
                readonly property size size: Qt.size(way.width, way.height)
                fragmentShader: "qrc:/App/src/ui/shaders/scrapgrain.frag.qsb"
            }
            TextMetrics { id: said; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.bodySize) } text: look.control.actionText }
            ShapePath {
                strokeWidth: Ui.sp(4)
                strokeColor: look.inks.red
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: look.arrow(look.width / 2 - Ui.sp(268), Ui.sp(276), look.width / 2 - said.advanceWidth / 2 - Ui.sp(44), look.foot + Ui.sp(98)) }
            }
        }
    }
    function arrow(x1, y1, x2, y2) {
        const u = Ui.sp(100) / 100
        return `M${x1} ${y1}C${x1 - 46 * u} ${y1 + 76 * u} ${x2 - 160 * u} ${y2 + 28 * u} ${x2} ${y2}M${x2 - 20 * u} ${y2 - 13 * u}L${x2} ${y2}L${x2 - 17 * u} ${y2 + 15 * u}`
    }
}

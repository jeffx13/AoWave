pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import App

Skin {
    id: look
    // a var, since a page may give its state properties of its own
    required property var control
    readonly property bool film: control.scene === "player"
    readonly property bool failed: control.failed === true
    onFailedChanged: if (failed) (shock.item as ShockPanel)?.strike()
    readonly property var way: ({
        library: { first: 0, rough: 2 },
        history: { first: 3, rough: 0 },
        downloads: { first: 6, rough: 1 },
        found: { first: 9, rough: 2 },
        player: { first: 1, rough: -1 }
    })[control.scene] ?? { first: 3, rough: 0 }
    MangaCast { id: cast }
    // where shows were looked for, posters would pass for what was found
    readonly property bool posters: cast.covers.length > 0 && control.scene !== "found" && control.scene !== "library"

    readonly property color white: Theme.night ? "#e5e4df" : "#fffdf8"
    readonly property real gap: Ui.sp(12)
    readonly property real across: width - Ui.pageMargin - (control.scene === "downloads" ? Ui.sp(14) : Ui.pageMargin)
    readonly property real tall_: height - Ui.sp(16)
    readonly property bool lower: tall_ > Ui.sp(400)
    readonly property real above: lower ? Math.round(tall_ * 0.57) : tall_
    readonly property real wide_: Math.round(across * 0.61)
    readonly property real lean_: Ui.sp(34)
    inset: film ? 0 : Ui.pageMargin + wide_ + gap + Ui.sp(30)
    foot: film ? height * 0.52 : (above - control.implicitHeight) / 2
    headline: 34
    frame: SlipFrame { slip: !look.film; width: look.film ? 0 : Math.max(160, (look.across - look.wide_ - look.gap - Ui.sp(30 + 24)) / Ui.sp(1000) * 1000) }

    component ShockPanel: MangaCut {
        function strike() { flash.strike() }
        fill: "#1b1718"
        edge: "#1b1718"
        rim: 4
        MangaShock { id: flash; anchors { fill: parent; margins: 4 } }
    }

    component Panel: MangaCut {
        id: framed
        property int turn: 0
        property int many: 1
        fill: look.film ? "#1b1718" : look.white
        edge: look.film ? "#fffdf8" : "#1b1718"
        rim: 4
        Row {
            anchors.centerIn: parent
            spacing: Ui.sp(14)
            Repeater {
                model: cast.covers.length === 0 ? 0 : Math.min(framed.many, cast.covers.length)
                MangaPoster {
                    required property int index
                    boxWide: (framed.width - Ui.sp(70) - (framed.many - 1) * Ui.sp(14)) / framed.many
                    boxHigh: framed.height - Ui.sp(32)
                    decode: 480
                    source: cast.at(look.way.first + framed.turn + index)
                }
            }
        }
    }
    component Rough: Item {
        id: rough
        property int turn: 0
        // how far the left and right sides lean, the sign giving the way
        property real l: 0
        property real r: 0
        MangaCut {
            anchors.fill: parent
            fill: look.white
            edge: "#1b1718"
            rim: 4
            a: Qt.point(Math.max(0, rough.l), 0)
            b: Qt.point(width - Math.max(0, -rough.r), 0)
            c: Qt.point(width - Math.max(0, rough.r), height)
            d: Qt.point(Math.max(0, -rough.l), height)
        }
        Item {
            id: sheet
            property real drawn: 1
            anchors { fill: parent; leftMargin: Math.abs(rough.l) + Ui.sp(26); rightMargin: Math.abs(rough.r) + Ui.sp(26); topMargin: Ui.sp(24); bottomMargin: Ui.sp(24) }
            NumberAnimation { id: drawing; target: sheet; property: "drawn"; from: 0; to: 1; duration: Theme.dur(2400); easing.type: Easing.InOutSine }
            Component.onCompleted: if (Theme.alive && !Theme.reduceMotion) drawing.start()
            Item {
                width: parent.width * sheet.drawn
                height: parent.height
                clip: true
                MangaSketch { width: sheet.width; height: sheet.height; kind: look.way.first + rough.turn }
            }
        }
        Shape {
            id: rules
            anchors.fill: parent
            layer.enabled: true
            layer.samples: 4
            function leftAt(y) { return rough.l > 0 ? rough.l * (1 - y / height) : -rough.l * y / height }
            function rightAt(y) { return width - (rough.r > 0 ? rough.r * y / height : -rough.r * (1 - y / height)) }
            function round(inset) {
                const low = height - inset, first = Qt.point(leftAt(inset) + inset, inset)
                return [first, Qt.point(rightAt(inset) - inset, inset), Qt.point(rightAt(low) - inset, low), Qt.point(leftAt(low) + inset, low), first]
            }
            ShapePath { strokeColor: "#7fc4e8"; strokeWidth: 2; fillColor: "transparent"; PathPolyline { path: rules.round(Ui.sp(14)) } }
            ShapePath { strokeColor: "#7fc4e8"; strokeWidth: 1.5; fillColor: "transparent"; strokeStyle: ShapePath.DashLine; dashPattern: [4, 3]; PathPolyline { path: rules.round(Ui.sp(24)) } }
        }
    }

    Loader {
        anchors.fill: parent
        active: look.film
        sourceComponent: Item {
            id: stage
            readonly property real part: (width - 2 * Ui.sp(40) + 2 * look.lean_ - 2 * look.gap) / 3
            Repeater {
                model: 3
                Panel {
                    required property int index
                    turn: index
                    x: Ui.sp(40) + index * (stage.part - look.lean_ + look.gap)
                    y: stage.height * 0.13
                    width: stage.part
                    height: stage.height * 0.34
                    a: Qt.point(index > 0 ? look.lean_ : 0, 0)
                    c: Qt.point(width - (index < 2 ? look.lean_ : 0), height)
                }
            }
        }
    }

    Item {
        visible: !look.film && !look.failed
        x: Ui.pageMargin
        width: look.across
        height: look.tall_
        Panel {
            visible: look.posters
            many: 3
            width: look.wide_
            height: look.above
            c: Qt.point(width - look.lean_, height)
        }
        MangaCut {
            visible: !look.posters
            width: look.wide_
            height: look.above
            fill: look.white
            edge: "#1b1718"
            rim: 4
            c: Qt.point(width - look.lean_, height)
            Picture { anchors { fill: parent; margins: 4; rightMargin: look.lean_ + 4 } opacity: 0.9; source: parent.visible ? "qrc:/App/resources/themes/manga/speed.webp" : ""; mipmap: true; asynchronous: true }
        }
        MangaCut {
            x: look.wide_ - look.lean_ + look.gap
            width: look.across - x
            height: look.above
            fill: look.white
            edge: "#1b1718"
            rim: 4
            a: Qt.point(look.lean_, 0)
        }
        Repeater {
            model: look.lower ? 3 : 0
            Loader {
                id: cell
                required property int index
                readonly property real l: [0, -Ui.sp(28), Ui.sp(30)][index]
                readonly property real r: [-Ui.sp(28), Ui.sp(30), 0][index]
                readonly property real one: Math.round(look.across * 0.31)
                readonly property real two: Math.round(look.across * 0.4)
                x: [0, one - Ui.sp(28) + look.gap, one - Ui.sp(28) + look.gap + two - Ui.sp(30) + look.gap][index]
                y: look.above + look.gap
                width: index === 0 ? one : index === 1 ? two : look.across - x
                height: look.tall_ - look.above - look.gap
                sourceComponent: index === look.way.rough || !look.posters ? rough : drawn
                Component { id: rough; Rough { turn: cell.index + 1; l: cell.l; r: cell.r } }
                Component {
                    id: drawn
                    Panel {
                        turn: cell.index + 1
                        a: Qt.point(Math.max(0, cell.l), 0)
                        b: Qt.point(width - Math.max(0, -cell.r), 0)
                        c: Qt.point(width - Math.max(0, cell.r), height)
                        d: Qt.point(Math.max(0, -cell.l), height)
                    }
                }
            }
        }
    }
    Loader {
        id: shock
        active: look.failed && !look.film
        x: Ui.pageMargin
        width: look.wide_
        height: look.tall_
        onLoaded: (item as ShockPanel).strike()
        sourceComponent: ShockPanel {}
    }
    Rectangle {
        visible: look.failed && !look.film
        x: Ui.pageMargin + look.wide_ + look.gap
        width: look.across - look.wide_ - look.gap
        height: look.tall_
        color: look.white
        border { width: 4; color: "#1b1718" }
    }
    Loader {
        active: look.control.scene === "found" && !look.failed && look.wide_ > Ui.sp(520)
        x: Ui.pageMargin + look.wide_ - Ui.sp(112) - width
        y: Ui.sp(20)
        sourceComponent: Item {
            id: ask
            readonly property SlowClock clock: SlowClock { on: look.visible && Theme.alive }
            readonly property real k: (1 - Math.cos(clock.time * 3.927)) / 2
            width: mark.implicitWidth
            height: Ui.sp(150)
            rotation: 10 - 16 * k
            transform: Translate { y: -Ui.sp(9) * ask.k }
            Repeater {
                model: 12
                Text {
                    required property int index
                    x: Math.cos(index / 6 * Math.PI) * Ui.sp(8)
                    y: Math.sin(index / 6 * Math.PI) * Ui.sp(8) - Ui.sp(20)
                    text: "?"
                    color: "#fffdf8"
                    font.pixelSize: Ui.tp(150)
                }
            }
            Text { id: mark; y: -Ui.sp(20); text: "?"; color: "#1b1718"; font.pixelSize: Ui.tp(150) }
        }
    }
}

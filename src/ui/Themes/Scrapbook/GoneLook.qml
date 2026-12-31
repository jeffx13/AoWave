pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    // control has the card's picture and k, 0 there and 1 gone
    required property var control
    readonly property real k: control.k
    readonly property bool back: control.back
    readonly property real snipped: Math.min(1, k / 0.6)
    readonly property real fall: Math.max(0, (k - 0.6) / 0.4)
    readonly property real out: Ui.sp(3)
    readonly property real wide: width + 2 * out
    readonly property real high: height + 2 * out
    readonly property real round: 2 * (wide + high)

    function at(far) {
        if (far <= wide) return { x: far - out, y: -out, way: 0 }
        if (far <= wide + high) return { x: width + out, y: far - wide - out, way: 90 }
        if (far <= 2 * wide + high) return { x: width + out - (far - wide - high), y: height + out, way: 180 }
        return { x: -out, y: height + out - (far - 2 * wide - high), way: 270 }
    }

    Rectangle {
        visible: look.back && look.fall > 0
        anchors { fill: parent; margins: -look.out }
        color: Theme.pal.paper
        opacity: Math.min(1, look.fall * 6)
        border { width: 1; color: Theme.pal.line }
    }

    Item {
        width: look.width
        height: look.height
        y: look.fall * look.fall * Ui.sp(230)
        x: look.fall * Ui.sp(18)
        rotation: look.fall * 17
        scale: 1 - 0.06 * look.fall
        opacity: 1 - Math.max(0, look.fall - 0.55) / 0.45
        transformOrigin: Item.TopRight
        Rectangle {
            visible: look.snipped > 0.98
            x: Ui.sp(5) + look.fall * Ui.sp(10)
            y: Ui.sp(8) + look.fall * Ui.sp(16)
            width: parent.width
            height: parent.height
            color: "#000000"
            opacity: 0.16
        }
        Picture {
            anchors.fill: parent
            source: look.control.picture.source
        }
    }

    Repeater {
        model: look.back || look.fall > 0 ? 0 : Math.max(8, Math.round(look.round / Ui.sp(13)))
        Rectangle {
            required property int index
            readonly property real far: (index + 0.5) * Ui.sp(13)
            readonly property var place: look.at(Math.min(far, look.round))
            readonly property bool done: far < look.snipped * look.round
            x: place.x - width / 2
            y: place.y - height / 2
            width: done ? Ui.sp(13.5) : Ui.sp(7)
            height: done ? Ui.sp(2.4) : Ui.sp(1.6)
            rotation: place.way
            antialiasing: true
            color: done ? "#80201408" : Theme.night ? "#e0fff2d8" : "#c0453425"
        }
    }

    Item {
        id: scissors
        visible: !look.back && look.k > 0 && look.fall < 0.5
        readonly property var place: look.at(look.snipped * look.round)
        readonly property real heading: place.way
        property real turned: heading
        Behavior on turned { RotationAnimation { duration: Theme.dur(60); direction: RotationAnimation.Shortest } }
        readonly property int snips: Math.max(3, Math.round(look.round / Ui.sp(190)))
        readonly property real open: 17 * Math.abs(Math.sin(look.snipped * snips * Math.PI))
        readonly property int closed: Math.floor(look.snipped * snips)
        onClosedChanged: if (closed > 0 && !look.back && look.control.index === 0) Sounds.play("snip", 0.95 + 0.04 * (closed % 3), 0.8)
        readonly property real long: Ui.sp(132)
        x: place.x
        y: place.y
        rotation: turned - 90
        opacity: 1 - look.fall * 2
        Repeater {
            model: [["b", 1], ["a", -1]]
            Picture {
                id: blade
                required property var modelData
                // 0.74 puts the point where the blades bite on the line
                x: -width / 2
                y: -height * 0.74
                height: scissors.long
                width: height * 0.43
                source: "qrc:/App/resources/themes/scrapbook/scissors-" + modelData[0] + ".webp"
                mipmap: true
                transform: Rotation { origin.x: scissors.long * 0.215; origin.y: scissors.long * 0.512; angle: blade.modelData[1] * scissors.open }
            }
        }
    }

    ScrapMend {
        visible: look.back && look.k < 0.42
        scale: 1 + Math.max(0, look.k - 0.22) * 3
        opacity: Math.min(1, (0.42 - look.k) * 8)
        readonly property bool down: look.back && look.k < 0.24
        onDownChanged: if (down && look.control.index === 0) Sounds.play("tape", 1, 0.9)
    }
}

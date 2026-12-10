pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import App

Skin {
    id: look
    required property PopupBack control
    readonly property bool dark: overlay && control.kind !== "menu"
    readonly property bool panel: control.kind === "panel"
    readonly property real open: height * control.unrolled
    RectangularShadow {
        visible: !look.panel
        width: parent.width
        height: look.open
        offset.y: Ui.sp(12)
        blur: Ui.sp(34)
        color: look.overlay || Theme.night ? "#80000000" : "#2e000000"
    }
    Rectangle {
        visible: !look.panel
        width: parent.width
        height: look.open
        color: look.dark ? Qt.alpha(look.pal.paper, look.control.strength) : look.pal.raised
    }
    InkStroke {
        visible: !look.panel
        // a small box over the video has no room for its strokes inside
        readonly property real out: Ui.sp(look.dark ? 5 : 0)
        x: -Ui.sp(11) - out
        y: -Ui.sp(9) - out
        width: parent.width - 2 * x
        height: look.open - 2 * y
        name: "box-1"
        rim: Ui.sp(30)
        ink: look.pal.text
        opacity: 0.9
    }
    // the stroke ends with the page, short of the bar beside it
    Item {
        id: sheet
        readonly property rect page: look.control.page
        visible: look.panel
        x: page.x
        y: page.y
        width: page.width
        height: page.height
        clip: true
        InkStroke {
            x: -sheet.x - Ui.sp(44)
            y: -sheet.y - Ui.sp(4)
            width: look.width + Ui.sp(88)
            height: look.height + Ui.sp(8)
            name: "panel"
            rim: Ui.sp(58)
            ink: Qt.alpha(look.pal.paper, Math.min(1, look.control.strength + 0.06))
        }
    }
}

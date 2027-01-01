pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: ticket
    // a number, a question mark or an icon's name
    property string stub: ""
    readonly property bool numbered: Number(stub) >= 0 && stub !== ""
    readonly property string icon: numbered || stub.length < 2 ? "" : stub
    // red, blue, gold or green
    property string pattern: "red"
    property bool punched: false
    // a date is stamped below the number
    property bool dated: false
    // the whole show is seen
    property bool whole: false
    property bool picked: false
    readonly property real end: Ui.sp(78)
    property real torn: 0
    readonly property bool tearing: tear.active
    function tearOff() { tear.active = !Theme.reduceMotion }

    ScrapCut { visible: ticket.picked; anchors { fill: parent; margins: -Ui.sp(4) } color: Theme.pal.chosen; casts: false }
    Item {
        id: paper
        anchors.fill: parent
        ShaderEffect {
            readonly property real pad: 14
            readonly property real stub: ticket.end
            readonly property real notch: Ui.sp(8)
            readonly property real punched: ticket.punched ? 1 : 0
            readonly property real dark: Theme.night ? 1 : 0
            readonly property real torn: ticket.torn
            readonly property size size: Qt.size(ticket.width, ticket.height)
            readonly property color nearby: Scenes.inks(Theme.night).near
            readonly property color distant: Scenes.inks(Theme.night).far
            readonly property vector4d fall: Qt.vector4d(1, 1.4, 3, 10)
            readonly property var tone: Scenes.tone("card", Theme.night)
            readonly property vector4d red: tone[0]
            readonly property vector4d green: tone[1]
            readonly property vector4d blue: tone[2]
            readonly property size lap: Qt.size(Ui.sp(480), Ui.sp(160))
            property Image source: Picture { source: "qrc:/App/resources/themes/scrapbook/stock.webp"; asynchronous: true; mipmap: true }
            property Image pattern: Picture { source: "qrc:/App/resources/themes/scrapbook/stub-" + ticket.pattern + ".webp"; asynchronous: true; mipmap: true }
            visible: source.status === Image.Ready && pattern.status === Image.Ready
            anchors { fill: parent; margins: -pad }
            fragmentShader: "qrc:/App/src/ui/shaders/scrapticket.frag.qsb"
        }
        Row {
            visible: ticket.icon === ""
            opacity: 1 - ticket.torn
            anchors { horizontalCenter: parent.left; horizontalCenterOffset: ticket.end / 2; verticalCenter: parent.verticalCenter; verticalCenterOffset: ticket.dated ? Math.min(0, ticket.height / 2 - Ui.sp(54)) : 0 }
            spacing: Ui.sp(1)
            Text {
                visible: ticket.numbered
                anchors.baseline: number.baseline
                text: "E"
                color: Scenes.tabInk
                font { pixelSize: Ui.tp(17); italic: true }
            }
            Text {
                id: number
                text: ticket.stub
                color: Scenes.tabInk
                font { pixelSize: Ui.tp(ticket.stub.length > 3 ? 21 : 29); italic: true }
            }
        }
        AppIcon {
            visible: ticket.icon !== ""
            opacity: 1 - ticket.torn
            anchors { horizontalCenter: parent.left; horizontalCenterOffset: ticket.end / 2; verticalCenter: parent.verticalCenter }
            name: ticket.icon
            size: Ui.sp(27)
            color: Scenes.tabInk
        }
    }
    Loader {
        id: tear
        active: false
        sourceComponent: Item {
            id: piece
            property real way: 0
            readonly property real late: Math.max(0, (way - 0.45) / 0.55)
            width: ticket.end
            height: ticket.height
            rotation: late > 0 ? -13 - 21 * late : -29 * way
            x: Ui.sp(late > 0 ? 36.7 * late - 5.9 : -13.1 * way)
            y: Ui.sp(late > 0 ? 5.5 + 154.5 * late : 12.2 * way)
            opacity: 1 - way
            ShaderEffectSource {
                x: -14
                y: -14
                width: ticket.end + 14
                height: ticket.height + 28
                sourceItem: paper
                sourceRect: Qt.rect(-14, -14, width, height)
                live: false
                onScheduledUpdateCompleted: if (ticket.torn === 0) {
                    ticket.torn = 1
                    off.start()
                }
            }
            SequentialAnimation {
                id: off
                NumberAnimation { target: piece; property: "way"; to: 1; duration: Theme.dur(300); easing.type: Easing.InQuad }
                PauseAnimation { duration: Theme.dur(1800) }
                NumberAnimation { target: ticket; property: "torn"; to: 0; duration: Theme.dur(200) }
                ScriptAction { script: tear.active = false }
            }
        }
    }
    ScrapPic { visible: ticket.whole; x: parent.width - Ui.sp(47); y: -Ui.sp(30); width: Ui.sp(72); height: Ui.sp(70); scale: 0.53; rotation: 12; name: "star1"; dim: "tack" }
}

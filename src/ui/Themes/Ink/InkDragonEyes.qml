pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: eyes
    // {eyes, z} from scenes.js, in stage units of unit points
    required property var place
    required property real unit
    property var dotted: [false, false]
    property bool held: false
    signal woke()

    readonly property real reach: Math.max(17, 36 * place.z) * unit
    function spot(i: int): point { return Qt.point(place.eyes[i][0] * unit, place.eyes[i][1] * unit) }
    // where it lies, its tip to the left, clear of the lists' tabs
    readonly property point rest: Qt.point(Math.max(spot(0).x - Ui.sp(292), Ui.sp(340)), Ui.sp(184))
    property int near: -1
    property point pointer

    function dot(i: int) {
        if (dotted[i]) return
        dotted = i === 0 ? [true, dotted[1]] : [dotted[0], true]
        held = dotted[0] !== dotted[1]
        Sounds.play("drop", 0.8 + 0.2 * i)
        if (dotted[0] && dotted[1]) wait.restart()
    }
    Timer { id: wait; interval: 650; onTriggered: eyes.woke() }

    HoverHandler {
        onPointChanged: eyes.pointer = point.position
        onHoveredChanged: if (!hovered) eyes.held = false
    }

    Repeater {
        model: 2
        Tinted {
            required property int index
            readonly property bool set: eyes.dotted[index]
            x: eyes.spot(index).x - width / 2
            y: eyes.spot(index).y - height / 2
            width: 27 * eyes.place.z * eyes.unit
            height: width
            scale: set ? 1 : 0.2
            opacity: set ? 1 : 0
            rotation: index * 130
            source: "qrc:/App/resources/themes/ink/blot-1.webp"
            ink: "#060608"
            Behavior on scale { NumberAnimation { duration: Theme.dur(230); easing.type: Easing.OutBack } }
            Behavior on opacity { NumberAnimation { duration: Theme.dur(90) } }
        }
    }

    Picture {
        id: brush
        // its tip stands near its lower left corner
        readonly property bool over: eyes.near >= 0 && !eyes.dotted[eyes.near]
        readonly property point tip: eyes.held ? eyes.pointer : over ? Qt.point(eyes.spot(eyes.near).x + Ui.sp(5), eyes.spot(eyes.near).y + Ui.sp(5))
                                                                     : Qt.point(eyes.rest.x, eyes.rest.y - (lying.containsMouse ? Ui.sp(7) : 0))
        readonly property bool up: eyes.held || over
        width: Ui.sp(178)
        height: width
        x: tip.x - width * 0.04
        y: tip.y - height * 0.95
        source: "qrc:/App/resources/themes/ink/brush.webp"
        sourceSize: Qt.size(Ui.sp(356), Ui.sp(356))
        mipmap: true
        transform: Rotation {
            origin.x: brush.width * 0.04
            origin.y: brush.height * 0.95
            angle: brush.up ? 4 : lying.containsMouse ? 36 : 43
            Behavior on angle { NumberAnimation { duration: Theme.dur(200); easing.type: Easing.OutCubic } }
        }
        Behavior on x { enabled: !eyes.held; NumberAnimation { duration: Theme.dur(220); easing.type: Easing.OutCubic } }
        Behavior on y { enabled: !eyes.held; NumberAnimation { duration: Theme.dur(220); easing.type: Easing.OutCubic } }
    }
    Tinted {
        x: eyes.rest.x - width * 0.7
        y: eyes.rest.y - height * 0.45
        width: Ui.sp(22)
        height: width
        source: "qrc:/App/resources/themes/ink/blot-2.webp"
        ink: Theme.pal.text
        opacity: 0.85
    }
    MouseArea {
        id: lying
        x: eyes.rest.x - Ui.sp(14)
        y: eyes.rest.y - Ui.sp(22)
        width: Ui.sp(170)
        height: Ui.sp(40)
        enabled: !eyes.held
        hoverEnabled: true
        cursorShape: enabled ? Qt.PointingHandCursor : undefined
        onClicked: eyes.held = true
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Dot the dragon's eyes")
        Accessible.onPressAction: { eyes.dot(0); eyes.dot(1) }
        Tip { parent: lying; visible: lying.containsMouse; text: qsTr("Dot the dragon's eyes") }
    }
    Repeater {
        model: 2
        MouseArea {
            required property int index
            x: eyes.spot(index).x - width / 2
            y: eyes.spot(index).y - height / 2
            width: Math.min(eyes.reach * 2, eyes.spot(1).x - eyes.spot(0).x)
            height: eyes.reach * 2
            hoverEnabled: true
            cursorShape: eyes.dotted[index] ? Qt.ArrowCursor : Qt.PointingHandCursor
            onContainsMouseChanged: eyes.near = containsMouse ? index : eyes.near === index ? -1 : eyes.near
            onClicked: eyes.dot(index)
        }
    }
}

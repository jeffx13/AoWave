pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: shore
    signal gone()
    property real k: 0
    property bool open: false
    property var letter: null

    function write() {
        const show = App.keepsakes.picks(0).find(each => !each.planned)
        if (!show) return { text: qsTr("Nothing is adrift. The sea kept your place."), link: "", cover: "" }
        const story = App.keepsakes.story(show.link), last = Ui.dateText(new Date(show.at * 1000), "dayLong")
        return Object.assign({ text: story.days > 1 ? qsTr("%1 days you spent with “%2”. The last was %3. The sea kept your place.").arg(story.days).arg(show.title).arg(last)
                                                    : qsTr("“%1” has been drifting since %2. The sea kept your place.").arg(show.title).arg(last) }, show)
    }
    Component.onCompleted: {
        letter = write()
        drift.start()
    }
    function leave() {
        open = false
        drift.stop()
        away.start()
    }
    function read() {
        if (open) return
        open = true
        patience.restart()
        Sounds.play("cork", 1, 0.8)
    }
    NumberAnimation { id: drift; target: shore; property: "k"; to: 1; duration: 2600; easing.type: Easing.OutSine; onFinished: shore.read() } // uilint: ok it drifts
    NumberAnimation { id: away; target: shore; property: "k"; to: 0; duration: 1600; easing.type: Easing.InSine; onFinished: shore.gone() } // uilint: ok it drifts
    Timer { id: patience; interval: 16000; onTriggered: shore.leave() }

    Loader {
        anchors { right: parent.right; bottom: parent.bottom }
        width: Ui.sp(460)
        height: Ui.sp(210)
        active: shore.k > 0
        sourceComponent: Item {
            id: bay
            clip: true
            layer.enabled: true
            layer.effect: ShaderEffect { readonly property real to: 0.62; readonly property real tail: 0; fragmentShader: "qrc:/App/src/ui/shaders/wave_ebb.frag.qsb" }
            readonly property real rise: Math.min(1, shore.k * 3)
            // repainted so that still water rises too
            onRiseChanged: { back.repaint(); front.repaint() }
            Stage {
                id: back
                anchors.fill: parent
                folder: "wave"
                running: Theme.alive && !Theme.reduceMotion
                onPaint: t => Scenes.bay(back, t, bay.rise, 0, Theme.night)
            }
            Picture {
                id: bottle
                property real t: back.time
                source: "qrc:/App/resources/themes/wave/bottle.webp"
                width: Ui.sp(58)
                height: width * sourceSize.height / Math.max(1, sourceSize.width)
                mipmap: true
                x: parent.width - shore.k * Ui.sp(230) + Math.sin(t * 0.7) * Ui.sp(6)
                y: parent.height - height - Ui.sp(4) + Math.sin(t * 1.35) * Ui.sp(6)
                rotation: (shore.open ? 24 : 13) + Math.sin(t * 1.35 + 0.9) * 8
                Behavior on scale { NumberAnimation { duration: Theme.dur(160) } }
                scale: touch.containsMouse && !shore.open ? 1.06 : 1
            }
            Stage {
                id: front
                anchors.fill: parent
                folder: "wave"
                running: back.running
                onPaint: t => Scenes.bay(front, t, bay.rise, 1, Theme.night)
            }
            MouseArea {
                id: touch
                x: bottle.x - Ui.sp(14)
                y: bottle.y - Ui.sp(6)
                width: bottle.width + Ui.sp(28)
                height: bottle.height
                enabled: !shore.open
                hoverEnabled: true
                cursorShape: enabled ? Qt.PointingHandCursor : undefined
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Message in a bottle")
                Accessible.onPressAction: shore.read()
                onClicked: shore.read()
            }
        }
    }

    Loader {
        id: sheet
        property real way: shore.open ? 1 : 0
        Behavior on way { NumberAnimation { duration: Theme.dur(420); easing.type: Easing.OutCubic } }
        active: way > 0
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: Ui.sp(34); bottomMargin: Ui.sp(178) }
        sourceComponent: Item {
            id: scroll
            Place.slip: true
            width: Ui.sp(400)
            height: words.height + Ui.sp(46)
            Item {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: parent.height * sheet.way
                clip: true
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: scroll.height
                    color: Theme.slip.card
                    border { width: 1.5; color: Theme.slip.key }
                    WavePaper { anchors { fill: parent; margins: 1.5 } }
                    Rectangle { anchors { fill: parent; margins: Ui.sp(5) } color: "transparent"; border { width: 1; color: Theme.slip.line } }
                    Row {
                        id: words
                        x: Ui.sp(22)
                        y: Ui.sp(23)
                        spacing: Ui.sp(18)
                        CoverImage { visible: String(source) !== ""; width: Ui.sp(96); height: Math.round(width * Ui.coverAspect); radius: 0; source: shore.letter?.cover ?? "" }
                        Column {
                            width: scroll.width - Ui.sp((shore.letter?.link ?? "") === "" ? 44 : 44 + 96 + 18)
                            spacing: Ui.sp(14)
                            Text {
                                width: parent.width
                                text: shore.letter?.text ?? ""
                                wrapMode: Text.Wrap
                                lineHeight: 1.15
                                color: Theme.slip.text
                                font.pixelSize: Ui.tp(Theme.bodySize)
                            }
                            Flow {
                                width: parent.width
                                spacing: Ui.sp(8)
                                AppButton { visible: (shore.letter?.link ?? "") !== ""; text: qsTr("Resume"); iconName: "play"; onClicked: { const link = shore.letter.link; App.resumeFromHistory(link, false); shore.gone() } }
                                AppButton { text: qsTr("Let it go"); secondary: true; onClicked: shore.gone() }
                            }
                        }
                    }
                }
            }
            Rectangle {
                x: -Ui.sp(6)
                y: parent.height * (1 - sheet.way) - height / 2
                width: parent.width + Ui.sp(12)
                height: Ui.sp(8)
                radius: Ui.sp(3)
                color: "#5a341c"
                border { width: 1; color: "#1d0f08" }
            }
        }
    }
}

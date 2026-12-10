pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Finale control
    readonly property int score: control.score
    readonly property bool still: Theme.reduceMotion
    readonly property real edge: { void width; return mapToItem(null, 0, 0).x }
    readonly property real fit: Math.max(Math.min(1, height / Ui.sp(860)), height / Ui.sp(1000))
    readonly property real unit: App.settings.uiScale * fit
    // where the picture may begin beside the words
    readonly property real clear: 420 / fit
    // ms since the words began to come, one line after the other
    property real said: 0
    function there(line) { return Math.max(0, Math.min(1, (said - 80 * line) / 200)) }
    SequentialAnimation {
        running: true
        PauseAnimation { duration: Theme.dur(900) }
        NumberAnimation { target: look; property: "said"; to: 520; duration: Theme.dur(520) }
    }
    component Rise: Translate {
        required property int line
        y: Ui.sp(10) * (1 - look.there(line))
    }
    // moments on the stage's clock, below 0 for not yet
    property real from: -1
    property real dotted: -1
    onScoreChanged: {
        if (score !== 10 || dotted >= 0 || still) return
        dotted = sky.time + 0.35
        for (let i = 0; i < marks.count; ++i) (marks.itemAt(i) as InkStill).come()
        jolt.restart()
    }
    NumberAnimation { id: opening; target: page; property: "reach"; from: 0; to: 1.9; duration: Theme.dur(380); easing.type: Easing.InQuad; running: true }

    Item {
        id: page
        property real reach: 0
        anchors.fill: parent
        layer.enabled: opening.running
        layer.effect: ShaderEffect {
            readonly property real reach: page.reach
            readonly property real wide: page.width / Math.max(1, page.height)
            readonly property point from: Qt.point(0.72, 0.46)
            fragmentShader: "qrc:/App/src/ui/shaders/ink_open.frag.qsb"
        }
        transform: Translate { id: shake }
        SequentialAnimation {
            id: jolt
            PauseAnimation { duration: Theme.dur(1330) }
            NumberAnimation { target: shake; property: "y"; to: 9; duration: Theme.dur(60) }
            NumberAnimation { target: shake; property: "y"; to: -7; duration: Theme.dur(60) }
            NumberAnimation { target: shake; property: "y"; to: 4; duration: Theme.dur(60) }
            NumberAnimation { target: shake; property: "y"; to: 0; duration: Theme.dur(60) }
        }
        Skinned { x: -look.edge; width: parent.width + look.edge; height: parent.height; part: "Paper"; control: look }
        InkEyes { id: eyes; owner: look }
        Stage {
            id: sky
            x: -look.edge
            width: parent.width + look.edge
            height: parent.height
            folder: "ink"
            running: look.control.visible && !look.still && (Theme.alive || look.from < 0 || time - look.from < 5)
            still: 6
            onPaint: t => {
                if (look.from < 0) look.from = t
                const since = look.still ? 99 : t - look.from
                Scenes.finale(Scenes.canvas(sky, t, Theme.night, look.unit, since, eyes), look.dotted < 0 ? -1 : t - look.dotted, look.clear)
            }
            Connections {
                target: Theme
                function onNightChanged() { sky.repaint() }
            }
        }
        Repeater {
            id: marks
            model: [[1010, 520, 330, 1800, 8], [600, 40, 250, 2150, -34], [1180, 250, 230, 2450, 22]]
            InkStill {
                required property var modelData
                visible: look.dotted >= 0
                x: sky.x + (modelData[0] + Math.max(look.clear - 420, sky.width / look.unit - 1440)) * look.unit
                y: Ui.sp(modelData[1]) * look.fit
                width: Ui.sp(modelData[2]) * look.fit
                height: width
                rotation: modelData[4]
                name: "claws"
                side: 1
                run: 0
                after: modelData[3]
                ink: look.pal.text
            }
        }

        ColumnLayout {
            x: Ui.sp(110) - look.edge
            y: Math.min(Ui.sp(436) * look.fit, parent.height - implicitHeight - Ui.sp(24))
            width: Ui.sp(400)
            spacing: 0
            Text {
                Layout.fillWidth: true
                text: look.control.show.title ?? ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: look.pal.text
                font.pixelSize: Ui.tp(text.length > 34 ? 30 : 40)
                lineHeight: 0.95
                opacity: look.there(0)
                transform: Rise { line: 0 }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(6)
                visible: text !== ""
                text: look.control.sum
                color: look.pal.sub
                font.pixelSize: Ui.tp(Theme.nameSize)
                wrapMode: Text.Wrap
                opacity: look.there(1)
                transform: Rise { line: 1 }
            }
            Text {
                Layout.topMargin: Ui.sp(20)
                visible: points.visible
                text: qsTr("Your score")
                color: look.pal.text
                font.pixelSize: Ui.tp(Theme.nameSize)
                opacity: look.there(2)
                transform: Rise { line: 2 }
            }
            Grid {
                id: points
                visible: look.control.services.length > 0
                opacity: look.there(3)
                transform: Rise { line: 3 }
                Layout.topMargin: Ui.sp(8)
                Layout.leftMargin: -Ui.sp(2)
                columns: 5
                columnSpacing: Ui.sp(10)
                rowSpacing: Ui.sp(9)
                Repeater {
                    model: 10
                    ScoreMark {
                        id: rung
                        finale: look.control
                        width: Ui.sp(52)
                        height: width
                        onGivenChanged: if (given) strike.restart()
                        SequentialAnimation {
                            id: strike
                            PropertyAction { target: rung; property: "scale"; value: Theme.reduceMotion ? 1 : 1.7 }
                            PauseAnimation { duration: Theme.dur(rung.index * 38) }
                            NumberAnimation { target: rung; property: "scale"; to: 1; duration: Theme.dur(130); easing.type: Easing.InQuad }
                        }
                        InkStroke {
                            visible: !rung.given
                            anchors.fill: parent
                            name: rung.index % 2 ? "frame-3" : "frame-1"
                            rim: Ui.sp(12)
                            ink: rung.hot ? look.pal.primary : look.pal.text
                            opacity: rung.hot ? 1 : 0.5
                        }
                        InkStroke {
                            visible: rung.given
                            anchors { fill: parent; margins: -Ui.sp(2) }
                            rotation: [-2, 0, 3][rung.index % 3]
                            name: "square-" + [3, 1, 2][rung.index % 3]
                            rim: Ui.sp(7)
                            ink: look.pal.primary
                        }
                        Text { anchors.centerIn: parent; text: rung.index + 1; color: rung.given ? "#fbf3e4" : look.pal.text; font.pixelSize: Ui.tp(Theme.nameSize) }
                        FocusRing { shown: rung.activeFocus }
                    }
                }
            }
            Row {
                Layout.topMargin: Ui.sp(26)
                Layout.leftMargin: Ui.sp(6)
                spacing: Ui.sp(24)
                opacity: look.there(4)
                transform: Rise { line: 4 }
                AppButton {
                    visible: !!look.control.show.genre
                    iconName: "search"
                    text: qsTr("More like this")
                    onClicked: look.control.more()
                }
                AppButton {
                    secondary: true
                    iconName: "x"
                    text: qsTr("Close")
                    focus: true
                    onClicked: look.control.close()
                }
            }
        }
    }
}

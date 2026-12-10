pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: camera
    property bool video: false

    Connections {
        target: App.keepsakes
        function onPhotoTaken(photo) {
            const old = shot.item as Item
            if (old) shot.active = false
            shot.photo = photo
            shot.active = true
        }
    }
    Loader {
        id: shot
        property var photo: ({})
        anchors.fill: parent
        active: false
        sourceComponent: Item {
            id: stage
            property real k: 0
            property real out: 0
            property real away: 0
            property point drag: Qt.point(0, 0)
            property real wobble: 0
            readonly property var photo: shot.photo

            property real shaken: 0
            function shake(far) {
                if (k < 1) shaken += far / 4200
                k = Math.min(1, k + far / 4200)
                if (k >= 1 && shaken > 0.5) Secrets.find("s-shake")
                wobble = Math.max(-7, Math.min(7, wobble + (far % 2 < 1 ? -1 : 1) * Math.min(3, far / 14)))
            }
            // ten steps a second are enough for what comes up this slowly, and spare the video
            Timer {
                interval: 100
                repeat: true
                running: stage.k < 1
                onTriggered: {
                    stage.k = Math.min(1, stage.k + 0.005)
                    stage.wobble *= 0.6
                }
            }
            Timer { interval: 3500; running: stage.k >= 1 && !hand.containsMouse && !hand.pressed; onTriggered: leave.start() }

            ScrapPrint {
                width: Ui.sp(camera.video ? 196 : 236)
                source: stage.photo.file ?? ""
                caption: [stage.photo.episode ?? "", Ui.dateText(new Date(), "day")].filter(part => part !== "").join(" · ")
                k: stage.k
                dark: false
                readonly property real rest: stage.width - width - Ui.sp(22)
                x: stage.width + (rest - stage.width) * stage.out + stage.drag.x - stage.away * stage.width * 0.42
                y: Math.round(stage.height * (camera.video ? 0.46 : 0.52)) + stage.drag.y - stage.away * stage.away * stage.height * 0.55
                rotation: 4 - 10 * (1 - stage.out) + stage.wobble - 46 * stage.away
                scale: 1 - 0.7 * stage.away
                opacity: 1 - Math.max(0, stage.away - 0.6) / 0.4
                ScrapTape { visible: stage.away > 0.02; x: parent.width * 0.32; y: -Ui.sp(9); width: parent.width * 0.36; height: Ui.sp(19); pattern: "blue" }

                MouseArea {
                    id: hand
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    property point last
                    property point from
                    onPressed: mouse => {
                        if (mouse.button === Qt.RightButton) return leave.start()
                        from = mapToItem(stage, mouse.x, mouse.y)
                        from.x -= stage.drag.x
                        from.y -= stage.drag.y
                    }
                    onPositionChanged: mouse => {
                        const at = mapToItem(stage, mouse.x, mouse.y)
                        const far = Math.hypot(at.x - last.x, at.y - last.y)
                        if (last.x !== 0 && far < 240) stage.shake(far)
                        last = at
                        if (pressedButtons & Qt.LeftButton) stage.drag = Qt.point(at.x - from.x, at.y - from.y)
                    }
                    onExited: last = Qt.point(0, 0)
                }
            }

            NumberAnimation { target: stage; property: "out"; from: 0; to: 1; running: true; duration: Theme.dur(420); easing.type: Easing.OutCubic }
            Component.onCompleted: Sounds.play("whirl", 1.3, 0.5)
            SequentialAnimation {
                id: leave
                NumberAnimation { target: stage; property: "away"; to: 1; duration: Theme.dur(620); easing.type: Easing.InQuad }
                ScriptAction { script: shot.active = false }
            }
        }
    }
}

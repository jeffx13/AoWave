pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool talking: control["busy"]
    MangaCast { id: cast }
    readonly property var covers: cast.covers
    function cover(i) { return covers.length > 0 ? covers[i % covers.length] : "" }
    ink: "#1b1718"
    frame: SlipFrame { slip: true }
    tall: Ui.sp(156)
    inset: pair.visible ? pair.width + Ui.sp(18) : 0
    onTalkingChanged: if (!talking && Theme.alive && !Theme.reduceMotion) { ping.visible = true; ping.land(0); hush.restart() }

    Rectangle { anchors.fill: parent; color: Theme.night ? "#e5c900" : "#ffe200"; border { width: 3; color: look.pal.key } }
    Item {
        id: pair
        property int shown: 6
        visible: look.width > Ui.sp(880) && look.covers.length > 0
        anchors { right: parent.right; rightMargin: Ui.sp(20); verticalCenter: parent.verticalCenter }
        width: Ui.sp(452)
        height: Ui.sp(130)

        Rectangle {
            y: Ui.sp(4)
            width: Ui.sp(66)
            height: Ui.sp(120)
            radius: Ui.sp(12)
            color: "#1b1718"
            rotation: -4
            antialiasing: true
            MangaPoster {
                anchors.centerIn: parent
                boxWide: Ui.sp(56)
                boxHigh: Ui.sp(90)
                rim: 0
                decode: 120
                source: look.cover(4)
            }
            Rectangle { x: Ui.sp(24); y: parent.height - Ui.sp(9); width: Ui.sp(18); height: Ui.sp(4); radius: height / 2; color: "#fffdf8" }
            SequentialAnimation on rotation {
                running: look.talking && look.visible && Theme.alive && !Theme.reduceMotion
                loops: Animation.Infinite
                alwaysRunToEnd: true
                NumberAnimation { to: 4; duration: Theme.dur(126) }
                NumberAnimation { to: -4; duration: Theme.dur(294) }
                PauseAnimation { duration: 400 }
            }
        }
        Picture { x: Ui.sp(96); y: -Ui.sp(6); width: Ui.sp(170); height: Ui.sp(68); source: "qrc:/App/resources/themes/manga/arrow.svg"; sourceSize.width: 340 }
        Repeater {
            model: [[158, 52, 52, 64, 9, 5], [214, 90, 38, 48, -8, 7]]
            delegate: Rectangle {
                required property var modelData
                x: Ui.sp(modelData[0]) - 2
                y: Ui.sp(modelData[1]) - 2
                width: Ui.sp(modelData[2]) + 4
                height: Ui.sp(modelData[3]) + 4
                rotation: modelData[4]
                antialiasing: true
                color: "#fffdf8"
                border { width: 2; color: "#1b1718" }
                MangaPoster {
                    anchors.centerIn: parent
                    boxWide: parent.width - Ui.sp(6)
                    boxHigh: parent.height - Ui.sp(6)
                    rim: 0
                    decode: 120
                    source: look.cover(parent.modelData[5])
                }
            }
        }
        Item {
            x: parent.width - width
            y: Ui.sp(6)
            width: Ui.sp(150)
            height: Ui.sp(120)
            transform: Translate { id: nudge }
            Rectangle { x: Ui.sp(60); y: Ui.sp(99); width: Ui.sp(30); height: Ui.sp(15); color: "#1b1718" }
            Rectangle { x: Ui.sp(34); y: Ui.sp(113); width: Ui.sp(82); height: Ui.sp(7); color: "#1b1718" }
            Rectangle {
                width: parent.width
                height: Ui.sp(100)
                radius: Ui.sp(6)
                color: "#1b1718"
                MangaPoster { anchors.centerIn: parent; boxWide: parent.width - Ui.sp(12); boxHigh: parent.height - Ui.sp(10); rim: 0; decode: 240; source: look.cover(pair.shown) }
            }
        }
        Rectangle {
            id: flying
            property int at: 0
            property real gone: 0
            visible: flight.running && gone > 0 && gone < 1
            x: Ui.sp(8 + 122 * Math.min(1, gone * 2) + 134 * Math.max(0, gone * 2 - 1))
            y: Ui.sp(50 - 50 * Math.min(1, gone * 2) + 44 * Math.max(0, gone * 2 - 1))
            width: Ui.sp(44)
            height: Ui.sp(60)
            color: "#1b1718"
            antialiasing: true
            rotation: -8 + 24 * gone
            scale: 0.6 + 0.8 * Math.min(gone, 1 - gone)
            MangaPoster { anchors.centerIn: parent; boxWide: parent.width - 4; boxHigh: parent.height - 4; rim: 0; decode: 120; source: look.cover(flying.at) }
        }
        SequentialAnimation {
            id: flight
            running: look.talking && look.visible && Theme.alive && !Theme.reduceMotion
            loops: Animation.Infinite
            NumberAnimation { target: flying; property: "gone"; from: 0; to: 1; duration: Theme.dur(330); easing.type: Easing.InOutQuad }
            ScriptAction { script: { pair.shown = flying.at; ++flying.at } }
            NumberAnimation { target: nudge; property: "y"; to: Ui.sp(4); duration: Theme.dur(36) }
            NumberAnimation { target: nudge; property: "y"; to: 0; duration: Theme.dur(54) }
            onStopped: nudge.y = 0
        }
        Timer { id: hush; interval: 1200; onTriggered: ping.visible = false }
        MangaSound { id: ping; visible: false; x: Ui.sp(240); y: -Ui.sp(16); rotation: -6; word: "pikon"; wide: 150; way: "spring" }
    }
}

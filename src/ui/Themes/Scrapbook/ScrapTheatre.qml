pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: theatre
    signal done()
    // 0 flat, 1 standing
    property real up: 0
    property real sway: 0

    // name is the file, at how far along, back how far behind the fold, late when it rises
    readonly property var cast: [
        { name: "pop-thunder", at: 0.5, back: 118, high: 250, late: 0.0 },
        { name: "pop-hero", at: 0.77, back: 62, high: 226, late: 0.14 },
        { name: "pop-dancer-0", at: 0.2, back: 26, high: 204, late: 0.26 },
        { name: "pop-dancer-1", at: 0.37, back: 6, high: 214, late: 0.36 },
        { name: "pop-dancer-2", at: 0.62, back: 14, high: 208, late: 0.46 }
    ]
    readonly property real floor_: height - Ui.sp(34)

    Item {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: parent.width * 0.08; rightMargin: parent.width * 0.08 }
        height: Ui.sp(46)
        opacity: Math.min(1, theatre.up * 3)
        transform: Translate { y: (1 - Math.min(1, theatre.up * 2)) * Ui.sp(60) }
        ScrapCut { anchors.fill: parent; color: Theme.night ? "#4b4137" : "#d9c49a"; cut: [0.012, 0.12, 0.988, 0, 1, 1, 0, 1]; rest: [2, 6, 10, 26] }
        Rectangle { y: parent.height * 0.34; width: parent.width; height: 1.5; color: "#55352c24" }
    }
    Repeater {
        model: theatre.cast
        Item {
            id: actor
            required property var modelData
            required property int index
            readonly property real k: Math.max(0, Math.min(1, (theatre.up - modelData.late) / 0.54))
            readonly property real high: Ui.sp(modelData.high)
            width: picture.width
            height: high
            x: theatre.width * modelData.at - width / 2
            y: theatre.floor_ - Ui.sp(modelData.back) - high
            visible: k > 0
            transform: [
                Rotation { origin.x: actor.width / 2; origin.y: actor.height; axis { x: 1; y: 0; z: 0 } angle: -88 * (1 - actor.k) },
                Rotation { origin.x: actor.width / 2; origin.y: actor.height; angle: theatre.sway * (actor.index % 2 ? 1 : -1) * (actor.index === 0 ? 2 : 4.5) }
            ]
            Rectangle {
                x: parent.width / 2 - width / 2
                anchors.bottom: parent.bottom
                anchors.bottomMargin: -Ui.sp(actor.modelData.back)
                width: Ui.sp(16)
                height: Ui.sp(actor.modelData.back) + actor.high * 0.3
                color: Theme.night ? "#5b5045" : "#e9ddc0"
                border { width: 1; color: "#33352c24" }
            }
            ScrapShade { x: parent.width * 0.2; y: parent.height - Ui.sp(5); width: parent.width * 0.6; height: Ui.sp(6); radius: Ui.sp(3); fall: [2, 6, 4, 14] }
            Picture {
                id: picture
                height: actor.high
                width: height * implicitWidth / Math.max(1, implicitHeight)
                source: "qrc:/App/resources/themes/scrapbook/" + actor.modelData.name + ".webp"
                asynchronous: true
                mipmap: true
            }
        }
    }
    SequentialAnimation {
        running: true
        ScriptAction { script: Sounds.play("page", 0.8, 0.9) }
        NumberAnimation { target: theatre; property: "up"; to: 1; duration: 1400; easing.type: Easing.OutBack } // uilint: ok called from the book
        ScriptAction { script: Sounds.play("thunder", 1.1, 0.35) }
        SequentialAnimation {
            loops: 4
            NumberAnimation { target: theatre; property: "sway"; to: 1; duration: 420; easing.type: Easing.InOutSine } // uilint: ok the dance
            ScriptAction { script: Sounds.play("pluck", 1, 0.4) }
            NumberAnimation { target: theatre; property: "sway"; to: -1; duration: 840; easing.type: Easing.InOutSine } // uilint: ok the dance
            ScriptAction { script: Sounds.play("pluck", 1.5, 0.35) }
            NumberAnimation { target: theatre; property: "sway"; to: 0; duration: 420; easing.type: Easing.InOutSine } // uilint: ok the dance
        }
        NumberAnimation { target: theatre; property: "up"; to: 0; duration: 700; easing.type: Easing.InCubic } // uilint: ok it folds itself
        ScriptAction { script: theatre.done() }
    }
}

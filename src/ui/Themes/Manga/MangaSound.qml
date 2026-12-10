pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: sound
    property string word: "pon"
    property real wide: 100
    // slam, drop or spring
    property string way: "slam"
    readonly property var box: Scenes.WORDS[word]
    readonly property real k: width / box[0]
    width: Ui.sp(wide)
    height: width * box[1] / box[0]

    function land(delay) {
        if (Theme.reduceMotion) return
        coming.stop()
        clock = -(delay ?? 0)
        coming.restart()
    }
    property real clock: Infinity
    readonly property real whole: Scenes.PACE[way][0] + Scenes.PACE[way][1] * box[2].length
    NumberAnimation { id: coming; target: sound; property: "clock"; to: sound.whole; duration: Math.max(1, sound.whole - sound.clock); onFinished: sound.clock = Infinity } // uilint: ok started only with motion on

    Repeater {
        model: sound.box[2]
        delegate: Item {
            id: letter
            required property int index
            required property var modelData
            readonly property var at: sound.clock === Infinity ? [1, 0, 0, 1, 1, 1]
                                      : Scenes.landed(sound.way, Math.max(0, Math.min(1, (sound.clock - index * Scenes.PACE[sound.way][1]) / Scenes.PACE[sound.way][0])))
            x: modelData[0] * sound.k + at[1]
            y: modelData[1] * sound.k + at[2]
            width: modelData[2] * sound.k
            height: modelData[3] * sound.k
            opacity: at[5]
            transform: Scale { origin.x: letter.width / 2; origin.y: letter.height / 2; xScale: letter.at[3]; yScale: letter.at[4] }
            clip: true
            Picture {
                x: -letter.modelData[0] * sound.k
                y: -letter.modelData[1] * sound.k
                width: sound.width
                height: sound.height
                source: "qrc:/App/resources/themes/manga/" + sound.word + ".webp"
                asynchronous: true
                mipmap: true
            }
        }
    }
}

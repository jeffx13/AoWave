pragma ComponentBehavior: Bound
import QtQuick

// bars of mist between two scenes, as [x, y, width, height] in a picture 1378 wide
Item {
    id: mist
    property string scene: ""
    property bool low: false
    // named is where the page's name ends, tooled how much of the right its button takes
    property real named: 0
    property real tooled: 0
    readonly property real rise: tooled / k + 39
    clip: true
    readonly property real k: height / (low ? 150 : 200)
    readonly property real end: named / k + 28
    readonly property var bars: scene === "library" ? [[-60, 166, 1600, 96], [-50, 150, 200, 40], [1060, 134, 420, 46]]
        : low ? [[-60, 140, 1600, 40], [-50, 78, Math.max(330, end) + 50, 52], [-50, 112, Math.max(510, end + 90) + 50, 40],
                                  [Math.max(470, end + 50), 130, 320, 24], [840, 118, 600, 40]].concat(tooled > 0 ? [[1378 - rise, 84, rise + 82, 46], [1308 - rise, 102, rise + 152, 40]] : [])
        : [[-60, 190, 1600, 40], [-50, 120, Math.max(240, end) + 50, 46], [-50, 150, Math.max(380, end + 90) + 50, 44], [Math.max(330, end + 40), 172, 380, 26],
           [700, 180, 260, 22], [905, 160, 240, 26], [1060, 128, 420, 46], [960, 152, 520, 46]]
    function place(x) { return x > 600 ? width - (1378 - x) * k : x * k }

    Repeater {
        model: mist.bars.length * 2
        Rectangle {
            required property int index
            readonly property var bar: mist.bars[index % mist.bars.length]
            readonly property bool rim: index < mist.bars.length
            x: mist.place(bar[0]) - (rim ? 1.5 : 0)
            y: bar[1] * mist.k - (rim ? 1.5 : 0)
            width: (bar[0] < -55 ? mist.width + 120 : bar[2] * mist.k) + (rim ? 3 : 0)
            height: bar[3] * mist.k + (rim ? 3 : 0)
            radius: height / 2
            color: rim ? Theme.pal.key : Theme.pal.paper
        }
    }
    // paper under the bars, so no rim shows inside the cloud
    Repeater {
        model: mist.bars.slice(1)
        Rectangle {
            required property var modelData
            x: mist.place(modelData[0]) + modelData[3] * 0.4 * mist.k
            y: (modelData[1] + modelData[3] * 0.5) * mist.k
            width: (modelData[2] - modelData[3] * 0.8) * mist.k
            height: mist.height - y
            color: Theme.pal.paper
        }
    }
    Rectangle { y: mist.height - 14 * mist.k; width: mist.width; height: 14 * mist.k + 1; color: Theme.pal.paper }
}

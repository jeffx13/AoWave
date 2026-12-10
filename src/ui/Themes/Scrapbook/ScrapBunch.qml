pragma ComponentBehavior: Bound
import QtQuick
import App

// flowers as [kind, height, x, y, turn], tape as [pattern, x, y, width, turn]
Item {
    id: bunch
    property var flowers: []
    property var held: null
    width: Ui.sp(250)
    height: Ui.sp(290)
    Repeater {
        model: bunch.flowers
        ScrapFlower {
            required property var modelData
            kind: modelData[0]
            high: Ui.sp(modelData[1])
            x: Ui.sp(modelData[2])
            y: Ui.sp(modelData[3])
            rotation: modelData[4]
        }
    }
    ScrapTape {
        visible: bunch.held !== null
        pattern: bunch.held?.[0] ?? "blue"
        x: Ui.sp(bunch.held?.[1] ?? 0)
        y: Ui.sp(bunch.held?.[2] ?? 0)
        width: Ui.sp(bunch.held?.[3] ?? 0)
        height: Ui.sp(23)
        rotation: bunch.held?.[4] ?? 0
    }
}

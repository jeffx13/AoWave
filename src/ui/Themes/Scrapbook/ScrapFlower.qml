import QtQuick
import App

ScrapPic {
    id: flower
    property string kind: "poppy"
    property real high: Ui.sp(200)
    readonly property real shape: ({ poppy: 493 / 654, larkspur: 262 / 389, lace: 292 / 368, bluebell: 183 / 282, pansy: 1, violets: 1 })[kind] ?? 1
    height: high
    width: Math.round(high * shape)
    name: "flower-" + kind
    dim: "flower"
}

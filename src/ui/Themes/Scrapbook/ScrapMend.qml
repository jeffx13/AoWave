import QtQuick
import App

ScrapTape {
    x: ((parent?.width ?? 0) - width) / 2
    y: -height / 2
    width: Math.min(Ui.sp(92), (parent?.width ?? 0) * 0.6)
    height: Ui.sp(22)
    rotation: -5
    pattern: "yellow"
    body: 0.86
}

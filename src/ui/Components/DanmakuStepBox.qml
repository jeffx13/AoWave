import QtQuick

// one of a danmaku setting's named steps; value is the setting, picked(step) sets it
AppComboBox {
    id: box
    required property string kind
    required property int value
    signal picked(int step)
    readonly property var steps: App.settings.danmakuSteps(kind)
    model: Ui.danmakuStepNames(kind)
    currentIndex: Math.max(0, steps.indexOf(value))
    onActivated: index => box.picked(box.steps[index])
}

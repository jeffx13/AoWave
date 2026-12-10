import QtQuick
import QtQuick.Layouts

Item {
    id: row
    property alias label: line.label
    property alias sublabel: line.sublabel
    property alias from: line.from
    property alias to: line.to
    property alias stepSize: line.stepSize
    property alias value: line.value
    property alias unitSuffix: line.unitSuffix
    property alias endText: line.endText
    property alias decimals: line.decimals
    property alias commitOnRelease: line.commitOnRelease
    property alias resetValue: line.resetValue
    signal moved(real v)

    Layout.fillWidth: true
    implicitHeight: line.implicitHeight + Ui.sp(6)
    opacity: enabled ? 1 : 0.45

    LabeledSlider {
        id: line
        stacked: true
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        onMoved: v => row.moved(v)
    }
}

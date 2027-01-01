import QtQuick
import QtQuick.Layouts

GridLayout {
    id: root

    property string label
    property string sublabel
    // shown while the pointer rests on the words
    property string more: ""
    property string highlight: ""
    property alias from:       slider.from
    property alias to:         slider.to
    property alias stepSize:   slider.stepSize
    property alias value:      slider.value
    property alias unitSuffix: slider.unitSuffix
    property alias endText:    slider.endText
    property alias decimals:   slider.decimals
    property bool  stacked: false
    // 0 takes what the label leaves
    property real  sliderWidth: 0
    readonly property bool lined: !stacked && sliderWidth > 0
    readonly property real valueWidth: {
        void valueMetrics.font
        return Math.ceil(Math.max(...[slider.textOf(slider.from), slider.textOf(slider.to), stacked ? "-100" : "-100%"].map(text => valueMetrics.advanceWidth(text))))
    }
    property bool  commitOnRelease: false
    // no Reset button while NaN
    property real  resetValue: NaN
    readonly property bool changed: !isNaN(resetValue) && Math.abs(slider.value - resetValue) > 1e-6
    readonly property bool overlay: Ui.inOverlay(root)
    signal moved(real v)

    Layout.fillWidth: true
    columns: stacked ? 2 : 3
    columnSpacing: Ui.sp(12)
    rowSpacing: stacked ? 2 : 0

    RowLayout {
        Layout.row: 0
        Layout.column: 0
        Layout.fillWidth: root.stacked || root.lined
        Layout.minimumHeight: isNaN(root.resetValue) ? 0 : resetButton.implicitHeight
        spacing: 4
        ColumnLayout {
            spacing: 0
            HoverHandler { id: wordsHover; enabled: root.more !== ""; margin: Ui.sp(8) }
            Tip { visible: wordsHover.hovered && root.more !== ""; text: root.more }
            Text {
                text: root.highlight === "" ? root.label : Ui.marked(root.label, root.highlight)
                textFormat: root.highlight === "" ? Text.PlainText : Text.StyledText
                // a layout's maximum width comes from its children, so without this the grid never fills its row
                Layout.fillWidth: true
                wrapMode: root.lined ? Text.Wrap : Text.NoWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: root.overlay ? Theme.onOverlay : Theme.textPrimary
                font.pixelSize: Ui.tp(Theme.bodySize)
            }
            Text {
                text: root.highlight === "" ? root.sublabel : Ui.marked(root.sublabel, root.highlight)
                textFormat: root.highlight === "" ? Text.PlainText : Text.StyledText
                visible: root.sublabel.length > 0
                color: root.overlay ? Theme.onOverlayDim : Theme.textMuted
                font.pixelSize: Ui.tp(Theme.captionSize)
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
        }
        IconButton {
            id: resetButton
            visible: root.changed
            size: "small"
            variant: root.overlay ? "overlay" : ""
            iconName: "rotate-ccw"
            tip: qsTr("Reset")
            accessibleName: qsTr("Reset %1").arg(root.label)
            onClicked: root.moved(root.resetValue)
        }
    }

    RowLayout {
        Layout.row: 0
        Layout.column: root.stacked ? 1 : 2
        Text {
            Layout.minimumWidth: root.valueWidth
            horizontalAlignment: Text.AlignRight
            text: slider.textOf(slider.value)
            color: root.overlay ? Theme.onOverlayDim : Theme.textMuted
            font.pixelSize: Ui.tp(Theme.bodySize)
            FontMetrics { id: valueMetrics; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.bodySize) } }
        }
    }

    AppSlider {
        id: slider
        Layout.row: root.stacked ? 1 : 0
        Layout.column: root.stacked ? 0 : 1
        Layout.columnSpan: root.stacked ? 2 : 1
        Layout.fillWidth: !root.lined
        Layout.preferredWidth: root.lined ? root.sliderWidth : -1
        property bool dragged: false
        onMoved: {
            if (root.commitOnRelease && pressed) dragged = true
            else root.moved(value)
        }
        onPressedChanged: {
            if (pressed || !dragged) return
            dragged = false
            root.moved(value)
        }
    }
}

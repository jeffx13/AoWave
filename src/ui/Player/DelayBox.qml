pragma ComponentBehavior: Bound
import QtQuick
import App

// how many seconds later something shows, in tenths
AppSpinBox {
    id: box
    property real seconds: 0
    property string tip
    signal moved(real seconds)

    bare: true
    implicitHeight: Ui.sp(34)
    implicitWidth: Ui.sp(124)
    focusPolicy: Qt.TabFocus
    from: -36000
    to: 36000
    value: Math.round(seconds * 10)
    textFromValue: (value, locale) => (value > 0 ? "+" : "") + (value / 10).toFixed(1) + " s"
    valueFromText: (text, locale) => Math.round((parseFloat(text.replace(",", ".")) || 0) * 10)
    validator: RegularExpressionValidator { regularExpression: /[-+]?[0-9]*[.,]?[0-9]*\s*s?/ }
    onValueModified: moved(value / 10)
    Loader {
        active: box.tip !== "" && box.hovered && !box.activeFocus
        sourceComponent: AppToolTip { parent: box; text: box.tip; visible: true }
    }
}

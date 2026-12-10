import QtQuick
import App

Skin {
    required property TabStrip control
    foot: Ui.sp(control.stacked ? 4 : 2)
}

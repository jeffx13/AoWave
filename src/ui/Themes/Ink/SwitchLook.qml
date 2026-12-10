import QtQuick
import App

Skin {
    id: look
    required property AppSwitch control
    readonly property bool on: control.checked
    Tinted {
        anchors.centerIn: parent
        width: Ui.sp(47)
        height: Ui.sp(24)
        source: "qrc:/App/resources/themes/ink/" + (look.on ? "cap-full.webp" : "cap.webp")
        ink: look.on ? look.pal.chosen : look.pal.text
        opacity: look.on ? 1 : 0.62
    }
    Tinted {
        x: Ui.sp(look.on ? 27 : 6) - Ui.sp(0.5)
        anchors.verticalCenter: parent.verticalCenter
        width: Ui.sp(14)
        height: width
        scale: look.on ? 1.2 : 1
        source: "qrc:/App/resources/themes/ink/dot-1.webp"
        ink: look.on ? "#d8432f" : look.pal.sub
        Behavior on x { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutBack } }
        Behavior on scale { NumberAnimation { duration: Theme.dur(160) } }
        Behavior on ink { ColorAnimation { duration: Theme.dur(100) } }
    }
}

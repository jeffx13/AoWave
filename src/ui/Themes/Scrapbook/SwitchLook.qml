import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property AppSwitch control
    readonly property bool dark: overlay || Theme.night
    readonly property bool on: control.checked
    Rectangle {
        anchors { fill: parent; topMargin: Ui.sp(1); bottomMargin: Ui.sp(1); leftMargin: -Ui.sp(1); rightMargin: -Ui.sp(1) }
        radius: height / 2
        color: look.on ? Scenes.inks(look.dark).green : look.pal.card
        border { width: look.on ? 0 : 1.5; color: Scenes.inks(look.dark).edge }
        Behavior on color { ColorAnimation { duration: Theme.dur(160) } }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                GradientStop { position: 0; color: look.on ? "#48000000" : "#24000000" }
                GradientStop { position: 0.22; color: "#00000000" }
                GradientStop { position: 1; color: "#00000000" }
            }
        }
        Tinted {
            visible: look.on
            x: Ui.sp(9)
            anchors.verticalCenter: parent.verticalCenter
            width: Ui.sp(12)
            height: Ui.sp(11)
            source: "qrc:/App/resources/themes/scrapbook/tick.webp"
            ink: "#ffffff"
        }
        ScrapPic {
            y: (parent.height - height) / 2 + 1
            x: look.on ? parent.width - width - Ui.sp(0) : Ui.sp(0)
            width: Ui.sp(24)
            height: width
            name: "tack"
            dim: look.on ? "tack" : "steel"
            dark: look.dark
            Behavior on x { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutBack } } // uilint: ok a tack that is pushed home
        }
    }
}

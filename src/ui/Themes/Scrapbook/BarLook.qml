pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property ProgressLine control
    readonly property bool dark: overlay || Theme.night
    readonly property bool bright: control.onPicture
    readonly property bool whole: control.stage === "" && control.turn < 0 && control.share >= 0.999
    readonly property var turns: [dark && side === 2 ? "#5fa8ea" : pal.accent, dark ? "#ff6b55" : "#cf3a2b", dark ? "#4f9c6d" : "#3f8f60", dark ? "#a78fe6" : "#8b6fd0"]
    readonly property bool blank: control.stage === "running" && control.share === 0
    Loader {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: look.whole ? Ui.sp(look.bright ? 9 : 14) : 0 }
        active: look.control.stage === ""
        sourceComponent: ScrapLine {
            height: Ui.sp(12)
            share: look.control.share
            over: look.whole ? (look.dark && !look.bright ? "#4f9c6d" : "#3f8f60") : look.bright ? "#2c6cb2" : look.turns[Math.max(0, look.control.turn) % 4]
            under: look.bright ? "#47352c24" : Qt.alpha(look.pal.text, 0.28)
            thick: Ui.sp(look.bright ? 9 : 12)
            Tinted {
                visible: look.whole
                anchors { right: parent.right; rightMargin: -Ui.sp(look.bright ? 10 : 15); verticalCenter: parent.verticalCenter; verticalCenterOffset: -Ui.sp(1) }
                width: Ui.sp(18)
                height: Ui.sp(16)
                source: "qrc:/App/resources/themes/scrapbook/tick.webp"
                ink: parent.over
            }
        }
    }
    Loader {
        active: look.control.marked && !look.whole
        x: parent.width * look.control.share - width / 2
        y: parent.height / 2 - Ui.sp(7)
        sourceComponent: ScrapRibbon { height: Ui.sp(21) }
    }
    Loader {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        active: look.control.stage !== ""
        sourceComponent: ScrapSlots { share: look.control.share; stage: look.control.stage; busy: look.blank }
    }
}

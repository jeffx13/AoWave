import QtQuick
import App

Item {
    id: mark
    property date day
    property bool dark: Theme.night
    readonly property color ink: dark ? "#ff8d78" : "#7c190b"
    width: Math.max(Ui.sp(56), date.implicitWidth + Ui.sp(16))
    height: Ui.sp(30)
    opacity: 1
    Tinted {
        anchors.fill: parent
        source: "qrc:/App/resources/themes/scrapbook/ring.webp"
        ink: mark.ink
    }
    Text {
        id: date
        anchors.centerIn: parent
        text: Ui.dateText(mark.day, "day")
        color: mark.ink
        font.pixelSize: Ui.tp(Theme.captionSize)
    }
}

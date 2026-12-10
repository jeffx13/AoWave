import QtQuick
import App

Skin {
    id: look
    required property var control
    implicitWidth: words.x + words.width + Ui.sp(28)
    implicitHeight: Math.max(photo.visible ? photo.height : 0, words.height) + Ui.sp(25)
    ScrapSlip { anchors { fill: parent; topMargin: -Ui.sp(2) } rotation: -0.6; dark: true; dim: "smoke"; opacity: 0.94 }
    ScrapCut {
        id: photo
        visible: look.control.cover !== ""
        x: Ui.sp(14)
        y: Ui.sp(13)
        width: Ui.sp(42)
        height: Ui.sp(58)
        rotation: -2
        dark: true
        color: "#e6dccb"
        rest: [1, 2, 2, 5]
        ScrapPoster { anchors { fill: parent; margins: Ui.sp(3) } decodeWidth: 120; source: look.control.cover }
    }
    Column {
        id: words
        x: photo.visible ? photo.x + photo.width + Ui.sp(13) : Ui.sp(20)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(Math.max(title.implicitWidth, line.implicitWidth), look.control.most - x - Ui.sp(28))
        spacing: Ui.sp(2)
        Text {
            id: title
            width: parent.width
            text: look.control.title
            textFormat: Text.PlainText
            color: look.pal.text
            font.pixelSize: Ui.tp(Theme.nameSize)
            elide: Text.ElideRight
        }
        Text {
            id: line
            visible: text !== ""
            width: parent.width
            text: look.control.line
            textFormat: Text.PlainText
            color: look.pal.sub
            font.pixelSize: Ui.tp(Theme.captionSize)
            elide: Text.ElideRight
        }
    }
}

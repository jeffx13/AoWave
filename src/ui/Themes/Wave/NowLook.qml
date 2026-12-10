import QtQuick
import App

Skin {
    id: look
    required property var control
    implicitWidth: words.x + words.width + Ui.sp(20)
    implicitHeight: Math.max(cover.visible ? cover.height : 0, words.height) + Ui.sp(18)
    PopupBack { anchors.fill: parent; kind: "box" }
    CoverImage {
        id: cover
        visible: look.control.cover !== ""
        x: Ui.sp(9)
        y: Ui.sp(9)
        width: Ui.sp(42)
        height: Ui.sp(58)
        radius: 0
        decodeWidth: 120
        source: look.control.cover
    }
    Column {
        id: words
        x: cover.visible ? cover.x + cover.width + Ui.sp(13) : Ui.sp(18)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(Math.max(title.implicitWidth, line.implicitWidth), look.control.most - x - Ui.sp(20))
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

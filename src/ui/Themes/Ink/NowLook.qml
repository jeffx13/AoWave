import QtQuick
import App

Skin {
    id: look
    required property var control
    implicitWidth: lines.x + lines.width + Ui.sp(60)
    implicitHeight: Ui.sp(82)
    InkStroke {
        anchors { fill: parent; leftMargin: -Ui.sp(14); rightMargin: -Ui.sp(20); topMargin: -Ui.sp(3); bottomMargin: -Ui.sp(3) }
        name: "stroke-3"
        rim: Ui.sp(40)
        tip: Ui.sp(60)
        ink: "#e60d0e11"
    }
    CoverImage {
        id: cover
        visible: look.control.cover !== ""
        x: Ui.sp(16)
        y: Ui.sp(13)
        width: Ui.sp(40)
        height: Ui.sp(56)
        radius: 0
        decodeWidth: 120
        source: look.control.cover
    }
    Column {
        id: lines
        x: cover.visible ? cover.x + cover.width + Ui.sp(13) : Ui.sp(22)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(Math.max(title.implicitWidth, line.implicitWidth), look.control.most - x - Ui.sp(60))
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
            color: "#cbc6ba"
            font.pixelSize: Ui.tp(Theme.captionSize)
            elide: Text.ElideRight
        }
    }
}

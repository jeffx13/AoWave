import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property string name: control["text"]
    readonly property bool today: name === qsTr("Today")
    // Chinese, Japanese and Korean stand upright, sign under sign
    readonly property bool stands: /[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/.test(name)
    function written(text) { return stands ? (text.match(/\d+|\S/gu) ?? []).join("\n") : text }
    Rectangle {
        width: Ui.sp(62)
        height: Ui.sp(Theme.look.history.row) * look.control["lines"] - Ui.sp(Theme.look.history.row - Theme.look.history.face)
        color: look.today ? "#ffe200" : Theme.night ? "#f7f1e6" : "#1b1718"
        Grid {
            anchors.centerIn: parent
            rotation: look.stands ? 0 : -90
            columns: look.stands ? 2 : 1
            layoutDirection: look.stands ? Qt.RightToLeft : Qt.LeftToRight
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter
            spacing: look.stands ? Ui.sp(5) : 0
            Text {
                text: look.written(look.name)
                horizontalAlignment: Text.AlignHCenter
                color: look.today || Theme.night ? "#1b1718" : "#ffffff"
                font.pixelSize: Ui.tp(20)
                lineHeight: 0.95
            }
            Text {
                readonly property string said: look.today ? "" : Ui.dateText(new Date(look.control["section"] + "T00:00:00"), "dayLong")
                visible: said !== "" && said !== look.name
                text: look.written(said)
                horizontalAlignment: Text.AlignHCenter
                color: Theme.night ? "#1b1718" : "#ffffff"
                font.pixelSize: Ui.tp(15)
            }
        }
    }
}

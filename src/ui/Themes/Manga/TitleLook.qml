import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool show: control["most"] !== undefined
    implicitWidth: strips.implicitWidth
    implicitHeight: strips.implicitHeight
    property real t: 1000
    NumberAnimation { id: coming; target: look; property: "t"; from: 0; to: 600; duration: Theme.dur(600) }
    readonly property string said: control["text"]
    onSaidChanged: if (said !== "" && Theme.alive && !Theme.reduceMotion) coming.restart()
    MangaWords {
        id: strips
        falls: look.show
        fly: i => { const k = Math.max(0, Math.min(1, (look.t - 40 - i * 45) / 120)); return look.show ? k * k : 1 - (1 - k) * (1 - k) }
        text: look.said
        size: look.show ? 36 : 34
        rows: look.show ? 4 : 2
        most: look.show ? Math.min(Ui.sp(760), look.control["most"]) : Ui.sp(760)
    }
}

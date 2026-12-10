pragma ComponentBehavior: Bound
import QtQuick
import App

// while k is under 1 the picture is still developing
Item {
    id: card
    property url source
    property string caption
    property real k: 1
    property bool dark: Theme.night
    readonly property real rim: Math.max(3, Math.round(width * 0.045))
    readonly property real foot: Math.round(Math.max(Math.min(width * 0.165, Ui.sp(60)), caption ? Ui.tp(24) : 0))
    readonly property real shape: picture.implicitWidth > 0 ? picture.implicitHeight / picture.implicitWidth : 0.5625
    height: Math.round((width - 2 * rim) * shape) + rim + foot

    ScrapShade { anchors.fill: parent; fall: [1, 3, 6, 14] }
    Rectangle { anchors.fill: parent; color: card.dark ? "#e8dfcd" : "#fdfaf2"; antialiasing: true }
    Picture {
        id: picture
        x: card.rim
        y: card.rim
        width: card.width - 2 * card.rim
        height: card.height - card.rim - card.foot
        source: card.source
        sourceSize.width: 640
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        antialiasing: true
        visible: card.k >= 1
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
    }
    Loader {
        active: card.k < 1
        anchors.fill: picture
        sourceComponent: ShaderEffect {
            readonly property real k: card.k
            readonly property size crop: {
                const have = from.implicitWidth / Math.max(1, from.implicitHeight), want = width / Math.max(1, height)
                return have > want ? Qt.size(want / have, 1) : Qt.size(1, have / want)
            }
            property Image source: Picture { id: from; source: card.source; sourceSize.width: 640; asynchronous: true }
            visible: from.status === Image.Ready
            fragmentShader: "qrc:/App/src/ui/shaders/scrapbook_develop.frag.qsb"
        }
    }
    Text {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: card.rim; rightMargin: card.rim; bottomMargin: Math.round((card.foot - height) / 2) }
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: card.caption
        color: "#2f3f63"
        font.pixelSize: Math.round(Math.max(Ui.tp(Theme.captionSize), Math.min(Ui.tp(Theme.bodySize), card.foot * 0.62)))
    }
}

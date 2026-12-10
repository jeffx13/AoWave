pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    clip: true

    Component {
        id: theatre
        ScrapTheatre {
            Component.onCompleted: Secrets.find("s-theatre")
            onDone: look.control.end()
        }
    }
    Component {
        id: album
        Item {
            id: rain
            readonly property var all: App.keepsakes.stickers.length > 0 ? App.keepsakes.stickers : ["first", "dawn", "night", "spree"].map(kind => ({ kind: kind }))
            property real t: 0
            Component.onCompleted: {
                Sounds.play("rustle", 1, 0.9)
                Secrets.find("s-album")
            }
            Repeater {
                model: 16
                ScrapSticker {
                    required property int index
                    readonly property real from: ((index * 0.618 + 0.11) % 1) * (rain.width - width)
                    readonly property real late: index % 8 * 0.06
                    readonly property real k: Math.max(0, Math.min(1, (rain.t - late) / 0.52))
                    sticker: rain.all[index % rain.all.length]
                    size: 0.8 + index % 3 * 0.15
                    visible: k > 0 && k < 1
                    x: from + Math.sin(k * 7 + index * 2) * Ui.sp(46)
                    y: -height - Ui.sp(20) + (rain.height + height + Ui.sp(40)) * k * (0.45 + 0.55 * k)
                    rotation: (index % 2 ? 1 : -1) * (20 + k * (90 + index * 11 % 140))
                    fold: Math.min(width, height) * (0.14 + 0.1 * Math.sin(k * 11 + index))
                    lift: 0.8
                }
            }
            NumberAnimation { target: rain; property: "t"; from: 0; to: 1; duration: 3600; running: true; onFinished: look.control.end() } // uilint: ok called from the book
        }
    }
    Loader {
        anchors.fill: parent
        sourceComponent: look.control.secret === "s-theatre" ? theatre : album
    }
}

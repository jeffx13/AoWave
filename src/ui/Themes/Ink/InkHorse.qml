import QtQuick
import App

// t counts the horse's strides
InkSprite {
    id: horse
    property real t
    readonly property int frame: Math.floor((t % 1) * 11)
    name: "horse-gallop"
    from: Qt.rect(frame % 4 / 4, Math.floor(frame / 4) / 3, 0.25, 1 / 3)
    transform: Translate { y: Math.sin(horse.t * 6.2832) * horse.width * 0.02 }
}

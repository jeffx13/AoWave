pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    // control has the card's picture and k, 0 there and 1 gone
    required property var control
    readonly property real k: control.k
    readonly property real falling: Math.max(0, (k - 0.22) / 0.78)

    Component.onCompleted: {
        pieces.seed = 1 + Math.floor((control.modelData.x * 7 + control.modelData.y * 3) % 997)
        pieces.poke = Qt.point(width * (0.3 + 0.4 * pieces.dice(91)), height * (0.25 + 0.3 * pieces.dice(92)))
        pieces.build()
        if (control.back) return
        // one for all that go together
        if (control.index === 0) Sounds.play("tear")
        cry.shout()
    }

    ShaderEffectSource {
        id: likeness
        visible: false
        width: look.width
        height: look.height
        sourceItem: look.control.picture
        mipmap: true
    }
    MangaShards {
        id: pieces
        anchors.fill: parent
        source: likeness
        reach: Math.min(1, look.k / 0.2) * Math.hypot(width, height)
        t: look.falling * 1.05
        opacity: 1 - Math.max(0, (look.falling - 0.65) / 0.35)
    }
    MangaCry { id: cry; x: pieces.poke.x; y: pieces.poke.y - Ui.sp(20); text: "ビリッ"; size: 30 }
}

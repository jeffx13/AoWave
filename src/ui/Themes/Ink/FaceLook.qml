import QtQuick
import App

Skin {
    id: look
    required property Item control
    room: inside
    cut: ({ shape: "../ink/cover", cut: 0.2, rim: 18, top: 0 })
    InkStroke { anchors.fill: parent; name: "cover"; rim: Ui.sp(18); ink: look.pal.tint }
    Item { id: inside; anchors.fill: parent }
}

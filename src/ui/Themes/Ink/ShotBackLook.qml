import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    cut: ({ shape: "../ink/cover", cut: 0.2, rim: 24, top: 0.5, seep: true })
    InkStroke { anchors.fill: parent; name: "cover"; rim: Ui.sp(24); ink: look.pal.tint }
}

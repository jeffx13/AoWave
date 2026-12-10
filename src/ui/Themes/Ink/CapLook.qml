import QtQuick
import App

Skin {
    id: look
    required property ChipBack control
    InkStroke { anchors.fill: parent; name: "frame-2"; rim: Ui.sp(8); ink: look.pal.text; opacity: 0.55 }
}

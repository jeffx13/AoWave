import QtQuick
import App

Skin {
    id: look
    required property Waiting control
    Picture {
        anchors.centerIn: parent
        width: Math.min(parent.height * 0.62, Ui.sp(120))
        height: width
        source: "qrc:/App/resources/themes/manga/roller.svg"
        sourceSize.width: 240
        mipmap: true
        RotationAnimator on rotation { running: look.control.visible && look.control.loading && !Theme.reduceMotion; from: 0; to: 360; duration: 1100; loops: Animation.Infinite }
    }
}

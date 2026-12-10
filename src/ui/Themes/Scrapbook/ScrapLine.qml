import QtQuick
import App

ShaderEffect {
    property real share: 0
    property color over: Theme.pal.accent
    property color under: Qt.alpha(Theme.pal.text, 0.28)
    property real thick: Ui.sp(12)
    property real thin: Ui.sp(7)
    readonly property size size: Qt.size(width, height)
    readonly property size lap: Qt.size(Ui.sp(1000), Ui.sp(700))
    readonly property size tall: Qt.size(thin, thick)
    property Image source: Picture {
        source: "qrc:/App/resources/themes/scrapbook/line.webp"
        mipmap: true
    }
    fragmentShader: "qrc:/App/src/ui/shaders/scrapline.frag.qsb"
}

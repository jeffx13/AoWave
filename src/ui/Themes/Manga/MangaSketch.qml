import QtQuick
import App

Picture {
    property int kind: 0
    source: "qrc:/App/resources/themes/manga/" + ("rough" + kind % 4 + ".svg")
    sourceSize.height: 400 * Ui.uiScale
    fillMode: Image.PreserveAspectFit
    asynchronous: true
    mipmap: true
}

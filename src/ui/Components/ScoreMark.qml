import QtQuick
import QtQuick.Controls
import App

// one of the ten points a finale takes, drawn by its theme
AbstractButton {
    id: mark
    required property int index
    required property Finale finale
    readonly property bool given: index < finale.score
    readonly property bool hot: hovered || activeFocus

    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: qsTr("Score %1").arg(index + 1)
    onClicked: finale.rate(index + 1)
    Keys.onPressed: event => Ui.clickOnEnter(event, mark)
    Place.pointer: Qt.PointingHandCursor
}

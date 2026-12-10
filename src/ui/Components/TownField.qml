pragma ComponentBehavior: Bound
import QtQuick
import App

AppTextField {
    id: field
    property var found: []
    // the one Enter takes
    property int at: 0
    function step(by) { at = Math.max(0, Math.min(found.length - 1, at + by)) }
    function take(town) {
        World.setTown(town)
        focus = false
    }

    iconName: "map-pin"
    placeholderText: qsTr("Town")
    showClearButton: true
    text: World.town
    onTextEdited: {
        found = text.trim().length > 1 ? World.towns(text) : []
        at = 0
        if (found.length > 0) suggestions.made()
    }
    onCleared: {
        found = []
        World.setTown({})
    }
    onAccepted: if (found.length > 0) take(found[at]); else if (text === "") take({})
    Keys.onDownPressed: event => { event.accepted = found.length > 0; step(1) }
    Keys.onUpPressed: event => { event.accepted = found.length > 0; step(-1) }
    onActiveFocusChanged: {
        if (activeFocus) return
        found = []
        text = Qt.binding(() => World.town)
        // a long name shows its beginning
        cursorPosition = 0
    }

    Later {
        id: suggestions
        anchors.fill: parent
        AppPopup {
            visible: field.found.length > 0
            y: field.height + Ui.sp(6) + Ui.hang
            width: field.width
            padding: Ui.sp(6)
            contentItem: Column {
                Repeater {
                    model: field.found
                    delegate: MenuRow {
                        id: row
                        required property var modelData
                        required property int index
                        width: parent.width
                        height: Ui.sp(34)
                        hot: index === field.at
                        HoverHandler { cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) field.at = row.index }
                        TapHandler { onTapped: field.take(row.modelData) }
                        Text {
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Ui.sp(10) }
                            text: row.modelData.name + ", " + row.modelData.land
                            elide: Text.ElideRight
                            color: row.ink
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                    }
                }
            }
        }
    }
}

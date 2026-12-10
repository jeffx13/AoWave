import QtQuick
import QtQuick.Controls

AppMenu {
    id: textMenu
    required property var target

    focus: false

    readonly property bool editable: !target.readOnly
    readonly property bool masked: target.echoMode !== undefined && target.echoMode !== TextInput.Normal
    readonly property bool selected: target.selectedText.length > 0
    readonly property string query: (selected ? target.selectedText : target.searchesWhole === true ? target.getText(0, target.length) : "")
                                    .trim().replace(/\s+/g, " ")

    component Separator: MenuSeparator {
        property bool shown: true
        visible: shown
        height: shown ? implicitHeight : 0
        padding: 0
        contentItem: Item {
            id: rule
            implicitHeight: look.skin?.tall || Ui.sp(12)
            Skinned { id: look; anchors.fill: parent; part: "MenuRule"; control: rule }
        }
        background: null
    }

    Action {
        property bool shown: textMenu.editable
        property string hint: "Ctrl+Z"
        text: qsTr("Undo")
        enabled: shown && textMenu.target.canUndo
        onTriggered: textMenu.target.undo()
    }
    Action {
        property bool shown: textMenu.editable
        property string hint: "Ctrl+Y"
        text: qsTr("Redo")
        enabled: shown && textMenu.target.canRedo
        onTriggered: textMenu.target.redo()
    }
    Separator { shown: textMenu.editable }
    Action {
        property bool shown: textMenu.editable
        property string hint: "Ctrl+X"
        text: qsTr("Cut")
        enabled: shown && textMenu.selected && !textMenu.masked
        onTriggered: textMenu.target.cut()
    }
    Action {
        property bool shown: !textMenu.masked
        // read-only text with nothing selected copies all of it
        readonly property bool whole: !textMenu.selected && !textMenu.editable
        property string hint: whole ? "" : "Ctrl+C"
        text: whole ? qsTr("Copy all") : qsTr("Copy")
        enabled: shown && (textMenu.selected || whole && textMenu.target.length > 0)
        onTriggered: {
            if (whole) textMenu.target.selectAll()
            textMenu.target.copy()
            if (whole) textMenu.target.deselect()
        }
    }
    Action {
        property bool shown: textMenu.editable
        property string hint: "Ctrl+V"
        text: qsTr("Paste")
        enabled: shown && textMenu.target.canPaste
        onTriggered: textMenu.target.paste()
    }
    Action {
        property bool shown: textMenu.editable
        property string hint: "Del"
        text: qsTr("Delete")
        enabled: shown && textMenu.selected
        onTriggered: textMenu.target.remove(textMenu.target.selectionStart, textMenu.target.selectionEnd)
    }
    Separator {}
    Action {
        property string hint: "Ctrl+A"
        text: qsTr("Select all")
        enabled: textMenu.target.length > 0
        onTriggered: textMenu.target.selectAll()
    }
    Action {
        property bool shown: textMenu.editable
        text: qsTr("Clear")
        enabled: shown && textMenu.target.length > 0
        onTriggered: textMenu.target.remove(0, textMenu.target.length)
    }
    Separator { shown: !textMenu.masked && textMenu.query.length > 0 }
    Action {
        property bool shown: !textMenu.masked && textMenu.query.length > 0
        text: qsTr("Search in AoWave")
        icon.name: "search"
        enabled: shown
        onTriggered: Ui.searchProviders(textMenu.query)
    }
    Action {
        property bool shown: !textMenu.masked && textMenu.query.length > 0
        text: qsTr("Search the web")
        icon.name: "globe"
        enabled: shown
        onTriggered: Ui.searchWeb(textMenu.query)
    }
}

import QtQuick
import QtQuick.Controls

// a label's right-click menu: its whole text, copied or searched for
AppMenu {
    id: labelMenu
    property string value: ""
    readonly property string query: value.trim().replace(/\s+/g, " ")

    function show(text) {
        value = text
        popup()
    }

    Action {
        text: qsTr("Copy")
        onTriggered: App.copyToClipboard(labelMenu.value)
    }
    Action {
        text: qsTr("Search the web")
        onTriggered: Ui.searchWeb(labelMenu.query)
    }
    Action {
        text: qsTr("Search providers for “%1”")
              .arg(labelMenu.query.length > 28 ? labelMenu.query.slice(0, 27) + "…" : labelMenu.query)
        onTriggered: Ui.searchProviders(labelMenu.query)
    }
}

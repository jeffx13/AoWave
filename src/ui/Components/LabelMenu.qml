import QtQuick
import QtQuick.Controls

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
        icon.name: "copy"
        onTriggered: App.copyToClipboard(labelMenu.value)
    }
    Action {
        text: qsTr("Search in AoWave")
        icon.name: "search"
        onTriggered: Ui.searchProviders(labelMenu.query)
    }
    Action {
        text: qsTr("Search the web")
        icon.name: "globe"
        onTriggered: Ui.searchWeb(labelMenu.query)
    }
}

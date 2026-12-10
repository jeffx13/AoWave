import QtQuick
import QtQuick.Controls
import App

AppMenu {
    id: menu
    modal: true
    // read when the menu opens, so a row that moves under it does not change what it acts on
    property var row: ({ link: "", title: "", provider: "", kind: "" })
    readonly property string playLabel: Ui.playLabel(row)
    readonly property string pageUrl: App.siteUrl(row.link, row.provider)
    property var remove: link => Ui.removeFromHistory([link])
    signal played()

    Action {
        property bool shown: menu.playLabel !== ""
        icon.name: "play"
        text: menu.playLabel
        onTriggered: {
            menu.played()
            Ui.playHistory(menu.row)
        }
    }
    Action {
        property bool shown: Ui.hasDetails(menu.row.provider)
        icon.name: "list-plus"
        text: qsTr("Queue")
        onTriggered: App.queueFromHistory(menu.row.link)
    }
    Action {
        property bool shown: Ui.hasDetails(menu.row.provider)
        icon.name: "download"
        text: qsTr("Download")
        onTriggered: App.downloadResume(menu.row.link, menu.row.watchState === "finished")
    }
    Action {
        property bool shown: Ui.hasDetails(menu.row.provider)
        icon.name: "details"
        text: qsTr("Details")
        onTriggered: App.openShowInfo(menu.row.link, menu.row.provider, menu.row.title)
    }
    Action {
        property bool shown: menu.row.kind === "local"
        icon.name: "copy"
        text: qsTr("Copy path")
        onTriggered: App.copyToClipboard(Ui.nativePath(menu.row.link))
    }
    Action {
        icon.name: "copy"
        text: qsTr("Copy title")
        onTriggered: App.copyToClipboard(menu.row.title)
    }
    Action {
        icon.name: "globe"
        text: qsTr("Search the web")
        onTriggered: Ui.searchWeb(menu.row.title)
    }
    Action {
        property bool shown: menu.pageUrl !== ""
        icon.name: "external-link"
        text: qsTr("Open on %1").arg(menu.row.provider)
        onTriggered: Qt.openUrlExternally(menu.pageUrl)
    }
    Action {
        property bool shown: menu.pageUrl !== ""
        icon.name: "link"
        text: qsTr("Copy link")
        onTriggered: App.copyToClipboard(menu.pageUrl)
    }
    Action {
        property bool destructive: true
        icon.name: "trash-2"
        text: qsTr("Remove from History")
        onTriggered: menu.remove(menu.row.link)
    }
}

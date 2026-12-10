import QtQuick
import QtQuick.Controls
import App

// of a show on a site's list, be it in the library or not
AppMenu {
    id: menu
    modal: true
    property string link: ""
    property string showTitle: ""
    property string provider: ""
    property string pageUrl: ""
    property string uploader: ""
    property int libraryType: -1
    signal played(bool queued)
    signal listed(int type)
    signal uploaderAsked()

    Action {
        icon.name: "play"
        text: qsTr("Play")
        onTriggered: menu.played(false)
    }
    Action {
        icon.name: "list-plus"
        text: qsTr("Queue")
        onTriggered: menu.played(true)
    }
    LibraryTypeMenu {
        currentType: menu.libraryType
        onPicked: type => menu.listed(type)
    }
    SearchOnMenu {
        showTitle: menu.showTitle
        ownProvider: menu.provider
    }
    Action {
        property bool shown: menu.uploader !== ""
        icon.name: "user"
        text: qsTr("Videos by %1").arg(menu.uploader)
        onTriggered: menu.uploaderAsked()
    }
    Action {
        icon.name: "copy"
        text: qsTr("Copy title")
        onTriggered: App.copyToClipboard(menu.showTitle)
    }
    Action {
        icon.name: "globe"
        text: qsTr("Search the web")
        onTriggered: Ui.searchWeb(menu.showTitle)
    }
    Action {
        property bool shown: menu.pageUrl !== ""
        icon.name: "external-link"
        text: qsTr("Open on %1").arg(menu.provider)
        onTriggered: Qt.openUrlExternally(menu.pageUrl)
    }
    Action {
        property bool shown: menu.pageUrl !== ""
        icon.name: "link"
        text: qsTr("Copy link")
        onTriggered: App.copyToClipboard(menu.pageUrl)
    }
    TextMenu.Separator { shown: menu.libraryType !== -1 }
    Action {
        property bool shown: menu.libraryType !== -1
        property bool destructive: true
        icon.name: "trash-2"
        text: qsTr("Remove from library")
        onTriggered: Ui.removeFromLibrary([menu.link])
    }
}

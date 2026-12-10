import QtQuick
import QtQuick.Controls
import App

// the lists a card's plus offers
LibraryTypeMenu {
    id: menu
    modal: true
    property string link: ""

    function openFor(link) {
        menu.link = link
        currentType = App.library.libraryTypeOf(link)
        popup()
    }

    TextMenu.Separator { shown: menu.currentType !== -1 }
    Action {
        property bool shown: menu.currentType !== -1
        property bool destructive: true
        icon.name: "trash-2"
        text: qsTr("Remove from library")
        onTriggered: Ui.removeFromLibrary([menu.link])
    }
}

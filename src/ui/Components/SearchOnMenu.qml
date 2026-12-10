pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

AppMenu {
    id: searchOnMenu

    property string showTitle: ""
    property string ownProvider: ""

    title: qsTr("Search on")
    iconName: "search"

    Instantiator {
        model: App.providers
        delegate: Action {
            id: providerAction
            required property int index
            required property var model
            property bool shown: providerAction.model.text !== searchOnMenu.ownProvider
            property url picture: App.providers.logo(providerAction.model.text)
            text: providerAction.model.text
        }
        onObjectAdded: (i, obj) => {
            obj.triggered.connect(() => Ui.searchOn(obj.index, searchOnMenu.showTitle))
            searchOnMenu.insertAction(i, obj)
        }
        onObjectRemoved: (i, obj) => searchOnMenu.removeAction(obj)
    }
}

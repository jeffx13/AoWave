pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

AppMenu {
    id: typeMenu

    property int currentType: -1
    property bool counted: false
    signal picked(int type)

    iconName: currentType === -1 ? "library" : "folder-open"
    title: currentType === -1 ? qsTr("Add to library") : qsTr("Move to list")

    Instantiator {
        model: Ui.libraryTypeOrder
        delegate: Action {
            required property int modelData
            icon.name: Ui.libraryTypeIcons[modelData]
            text: { void App.library.displayedCount; return Ui.libraryTypeNames[modelData] + (typeMenu.counted ? "  " + App.library.count(modelData) : "") }
        }
        onObjectAdded: (i, obj) => {
            obj.enabled = Qt.binding(() => typeMenu.currentType !== obj.modelData)
            obj.triggered.connect(() => typeMenu.picked(obj.modelData))
            typeMenu.insertAction(i, obj)
        }
        onObjectRemoved: (i, obj) => typeMenu.removeAction(obj)
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import App

QtObject {
    id: cast
    property int most: 16
    property var covers: []
    function at(i) { return covers.length > 0 ? covers[i % covers.length] : "" }
    function gather() {
        const found = []
        for (let i = 0; i < rows.count && found.length < most; ++i) {
            const cover = (rows.objectAt(i) as Entry)?.cover ?? ""
            if (cover !== "" && !found.includes(cover)) found.push(cover)
        }
        covers = found
    }
    // the model itself, since a search on History empties its view
    readonly property Instantiator rows: Instantiator {
        id: rows
        model: App.library.historyModel
        delegate: Entry { onCoverChanged: Qt.callLater(cast.gather) }
        onObjectAdded: Qt.callLater(cast.gather)
        onObjectRemoved: Qt.callLater(cast.gather)
    }
    component Entry: QtObject { required property string cover }
}

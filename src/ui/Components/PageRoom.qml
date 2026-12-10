pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: room
    property real starts: 0
    property Flickable view: null
    anchors { fill: parent; topMargin: starts }
    clip: true
    // the list stays put, since moving it lays it out on whole units, not whole pixels at 150 %
    readonly property Item still: stays
    Item { id: stays; y: -room.starts; width: room.width; height: room.height + room.starts }
    Loader {
        width: parent.width
        z: 9
        active: Theme.look.pageTop.edge
        sourceComponent: Skinned { part: "Edge"; control: room }
    }
    WheelPass { parent: room.parent; anchors.fill: parent; z: -1; visible: room.visible; to: room.view }
}

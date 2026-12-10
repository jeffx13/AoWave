pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

// 1 or 2 says which of the two lines a subtitle is
Row {
    id: root
    // 3 is both, for a file with two languages
    property int slot: 0
    // a picked one stays picked while subtitles are hidden
    property bool shown: true
    property string name: ""
    readonly property bool hovered: hover.hovered
    signal picked(int slot)

    spacing: Ui.sp(4)
    HoverHandler { id: hover }

    Repeater {
        model: 2
        delegate: AbstractButton {
            id: place
            required property int index
            readonly property bool on: (root.slot & (place.index + 1)) !== 0
            readonly property string tip: on ? qsTr("Turn off")
                                             : index === 0 ? qsTr("Show as the first subtitle") : qsTr("Show as the second subtitle")
            implicitWidth: Ui.sp(32)
            implicitHeight: Ui.sp(30)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            checkable: false
            Accessible.name: root.name !== "" ? Ui.labelled(root.name, place.tip) : place.tip
            Accessible.checkable: true
            Accessible.checked: place.on
            onClicked: root.picked(place.index + 1)
            Keys.onPressed: event => Ui.clickOnEnter(event, place)
            FocusRing { shown: place.visualFocus }

            background: Rectangle {
                opacity: place.on && !root.shown ? 0.5 : 1
                color: place.on ? Theme.over.text : place.hovered ? Theme.overlayFillActive : Theme.over.paper
                border.width: 1
                border.color: place.on || place.hovered ? Theme.over.text : Theme.over.key
                Behavior on color { ColorAnimation { duration: Theme.dur(100) } }
            }
            contentItem: Text {
                text: place.index + 1
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: place.on ? Theme.over.paper : Theme.over.text
                font.pixelSize: Ui.tp(Theme.metadataSize)
            }
            Place.pointer: Qt.PointingHandCursor
            Loader {
                active: place.hovered
                sourceComponent: AppToolTip { parent: place; text: place.tip; visible: true }
            }
        }
    }
}

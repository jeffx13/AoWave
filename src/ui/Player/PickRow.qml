pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

AbstractButton {
    id: pick
    property string detail: ""
    property bool chosen: false
    // it did not work, or is not for everyone
    property bool pale: false
    // a dot that says how it fares
    property color mark: "transparent"
    property string tag: ""
    default property alias extra: tail.data

    implicitHeight: Math.max(Ui.sp(40), words.implicitHeight + Ui.sp(12))
    padding: 0
    // a click leaves the player its keys
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: text
    Accessible.description: detail
    Accessible.checkable: true
    Accessible.checked: chosen
    // a double click is one choice
    onDoubleClicked: {}

    Keys.onPressed: event => Ui.clickOnEnter(event, pick)

    background: ListRow { id: ground; current: pick.chosen; hovered: pick.hovered; keyed: pick.visualFocus }
    contentItem: RowLayout {
        spacing: Ui.sp(10)
        Rectangle {
            visible: pick.mark.a > 0
            Layout.leftMargin: Ui.sp(10)
            implicitWidth: Ui.sp(8)
            implicitHeight: implicitWidth
            radius: width / 2
            color: pick.chosen ? ground.ink : pick.mark
        }
        ColumnLayout {
            id: words
            Layout.leftMargin: pick.mark.a > 0 ? 0 : Ui.sp(10)
            spacing: 0
            Text {
                id: name
                Layout.fillWidth: true
                text: pick.text
                color: pick.pale && !pick.chosen ? Theme.onOverlayFaint : ground.ink
                font.pixelSize: Ui.tp(Theme.bodySize)
                elide: Text.ElideRight
            }
            Text {
                id: small
                Layout.fillWidth: true
                visible: text !== ""
                text: pick.detail
                color: pick.chosen ? ground.ink : Theme.onOverlayDim
                font.pixelSize: Ui.tp(Theme.captionSize)
                elide: Text.ElideMiddle
            }
        }
        Chip { visible: pick.tag !== ""; label: pick.tag }
        Row { id: tail; Layout.rightMargin: Ui.sp(8); visible: children.length > 0 }
        AppIcon {
            visible: tail.children.length === 0
            Layout.rightMargin: Ui.sp(10)
            opacity: pick.chosen ? 1 : 0
            name: "check"
            size: Ui.sp(17)
            color: ground.ink
        }
    }
    Place.pointer: Qt.PointingHandCursor
    Loader {
        active: pick.hovered && (name.truncated || small.truncated)
        sourceComponent: AppToolTip { parent: pick; text: pick.detail !== "" ? pick.text + "\n" + pick.detail : pick.text; visible: true }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: head
    property string text: ""
    property string iconName: ""
    property int size: Theme.headingSize
    property color color: Theme.textPrimary
    property bool ruled: true
    default property alias items: end.data
    readonly property Measures.OfHeading plate: ruled && Theme.look.heading.plate ? Theme.look.heading : null
    spacing: Ui.sp(14)

    Text {
        Layout.fillWidth: implicitWidth > head.width * 0.8
        id: words
        readonly property real before: Ui.sp(head.plate?.left ?? 0)
        leftPadding: before + (head.iconName !== "" ? Ui.sp(30) : 0)
        rightPadding: Ui.sp(head.plate?.right ?? 0)
        topPadding: Ui.sp(head.plate?.above ?? 0)
        bottomPadding: Ui.sp(head.plate?.below ?? 0)
        AppIcon {
            visible: head.iconName !== ""
            name: head.iconName
            x: words.before
            y: words.topPadding + (words.contentHeight - height) / 2
            size: Ui.sp(20)
            color: head.plate ? words.color : Theme.textAccent
        }
        Loader { id: under; z: -1; anchors.fill: parent; active: head.plate !== null; sourceComponent: Skinned { part: "Heading"; control: head } }
        text: head.text
        elide: Text.ElideRight
        color: (under.item as Skinned)?.skin?.ink ?? head.color
        font.pixelSize: Ui.tp(head.size)
        Accessible.role: Accessible.Heading
        Accessible.name: text
    }
    Skinned { id: rule; visible: head.ruled; opacity: width < Ui.sp(36) ? 0 : 1; Layout.fillWidth: true; Layout.preferredHeight: Ui.sp(8); part: "Rule"; control: rule }
    Item { visible: !head.ruled; Layout.fillWidth: true }
    RowLayout { id: end; visible: children.length > 0; spacing: Ui.sp(10) }
}

import QtQuick

Item {
    id: title
    property string text: ""
    // on Settings' lower painting
    property bool low: false
    readonly property Measures.OfPageTop cut: Theme.look.pageTop
    // a low painting that is higher on one page leaves the name where it is on the others
    readonly property real extra: low && parent ? Math.max(0, parent.height - Ui.sp(cut.low)) : 0
    anchors { left: parent?.left; bottom: parent?.bottom; leftMargin: Ui.sp(low ? cut.lowLeft : cut.left); bottomMargin: Ui.sp(low ? cut.lowFoot : cut.foot) + extra }
    implicitWidth: look.implicitWidth
    implicitHeight: look.implicitHeight
    Accessible.role: Accessible.Heading
    Accessible.name: text
    Skinned { id: look; part: "Title"; control: title }
}

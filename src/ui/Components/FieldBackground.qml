import QtQuick

Item {
    id: back
    property bool focused: false
    property bool hovered: false
    readonly property bool overlay: Ui.inOverlay(back)
    Skinned { anchors.fill: parent; part: "Field"; control: back }
}

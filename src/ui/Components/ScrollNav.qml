import QtQuick

IconButton {
    id: nav
    required property GridView view
    property bool endless: false
    readonly property real foot: view.originY + Math.max(0, view.contentHeight + view.bottomMargin - view.height)
    readonly property bool up: endless || view.contentY >= foot - 36
    size: "large"
    variant: "accent"
    iconName: up ? "arrow-up" : "arrow-down"
    tip: up ? qsTr("Scroll to top") : qsTr("Scroll to bottom")
    opacity: (endless ? view.contentY - view.originY > view.height / 2 : view.contentHeight > view.height * 1.5) ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
    onClicked: {
        travel.stop()
        travel.to = up ? view.originY : foot
        travel.start()
    }
    NumberAnimation { id: travel; target: nav.view; property: "contentY"; duration: Theme.dur(480); easing.type: Easing.InOutCubic }
    Connections {
        target: nav.view
        function onMovementStarted() { travel.stop() }
    }
}

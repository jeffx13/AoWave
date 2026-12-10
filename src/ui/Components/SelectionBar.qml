import QtQuick
import QtQuick.Layouts
import App

Item {
    id: bar
    property int count: 0
    // instead of the count while nothing is picked yet
    property string hint: ""
    required property Item tools
    default property alias actions: row.data
    signal dropped()

    Place.over: Theme.look.selection.dark
    readonly property bool atop: Theme.look.selection.atop
    // what a list keeps free under its last row
    readonly property real room: visible && !atop ? height + Ui.sp(40) : 0
    z: 6
    x: atop ? tools.x : Math.round((parent.width - width) / 2)
    y: atop ? tools.y - 1 : parent.height - height - Ui.sp(26)
    width: atop ? tools.width : Math.min(whole.implicitWidth + Ui.sp(26), parent.width - 2 * Ui.pageMargin)
    height: atop ? tools.height + 2 : Ui.sp(52)

    // too narrow for the words of its buttons
    property real needed: 0
    readonly property bool tight: needed > (atop ? width : parent.width - 2 * Ui.pageMargin) - Ui.sp(26)
    onTightChanged: {
        for (const button of row.children) if (button.wordless !== undefined) button.wordless = tight
    }
    Connections { target: Ui; function onUiScaleChanged() { bar.needed = 0 } }

    Skinned { id: ground; anchors.fill: parent; part: "Picked"; control: bar }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true }
    RowLayout {
        id: whole
        anchors { fill: parent; leftMargin: Ui.sp(18); rightMargin: Ui.sp(8) }
        spacing: Ui.sp(8)
        onImplicitWidthChanged: if (!bar.tight) bar.needed = implicitWidth
        Text {
            Layout.rightMargin: Ui.sp(8)
            // room for a long count, so the buttons stay put as it grows
            Layout.preferredWidth: { void said.font.pixelSize; return Math.ceil(Math.max(implicitWidth,
                said.advanceWidth(qsTr("%1 selected").arg(888)), said.advanceWidth(bar.hint))) }
            FontMetrics { id: said; font.pixelSize: Ui.tp(Theme.bodySize) }
            text: bar.count === 0 && bar.hint !== "" ? bar.hint : qsTr("%1 selected").arg(bar.count)
            color: ground.skin?.ink ?? Theme.textPrimary
            font.pixelSize: Ui.tp(Theme.bodySize)
        }
        RowLayout { id: row; Layout.fillWidth: true; spacing: Ui.sp(8) }
        IconButton { iconName: "x"; tip: qsTr("Clear selection"); onClicked: bar.dropped() }
    }
}

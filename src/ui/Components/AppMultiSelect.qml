pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Control {
    id: picker

    property var model: []
    property var selected: []
    property string placeholderText: qsTr("None")
    property int fontSize: Theme.bodySize
    signal toggled(string code, bool on)

    readonly property var names: model.filter(entry => selected.indexOf(entry.code) >= 0).map(entry => entry.name)
    readonly property string summary: names.join(", ")
    // a list too long for the field gives its count, and the whole list on hover
    readonly property bool summaryFits: summaryMetrics.advanceWidth(summary) <= width - 42
    FontMetrics { id: summaryMetrics; font: picker.font }

    implicitWidth: Ui.sp(200)
    implicitHeight: Ui.controlHeight
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Keys.onPressed: event => {
        if (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter
                && event.key !== Qt.Key_Down) return
        event.accepted = true
        if (!listPopup.visible) listPopup.open()
    }
    Accessible.role: Accessible.ComboBox
    Accessible.name: Ui.labelOf(picker) || placeholderText
    Accessible.description: summary
    font.family: Ui.fontFamily
    font.pixelSize: Ui.sp(fontSize)

    background: FieldBackground {
        focused: listPopup.visible
        hovered: picker.hovered
        FocusRing { shown: picker.visualFocus; radius: parent.radius + 3 }
    }

    contentItem: Text {
        leftPadding: 12
        rightPadding: 30
        text: picker.summary.length === 0 ? picker.placeholderText
            : picker.summaryFits ? picker.summary : qsTr("%1 selected").arg(picker.names.length)
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        font: picker.font
        color: picker.summary.length > 0 ? Theme.textPrimary : Theme.textMuted
    }

    AppIcon {
        x: picker.width - width - 12
        anchors.verticalCenter: parent.verticalCenter
        name: "chevron-down"
        size: Ui.sp(14)
        color: listPopup.visible ? Theme.textAccent : Theme.textMuted
        rotation: listPopup.visible ? 180 : 0
        Behavior on rotation { NumberAnimation { duration: Theme.dur(150); easing.type: Easing.OutCubic } }
    }

    TapHandler {
        onTapped: listPopup.visible ? listPopup.close() : listPopup.open()
    }
    AppToolTip {
        visible: picker.hovered && !listPopup.visible && picker.summary.length > 0 && !picker.summaryFits
        text: picker.summary
    }

    // as AppComboBox's: the field's width, flipped when needed, a search box for long lists
    Popup {
        id: listPopup
        readonly property bool searchable: picker.model.length > 12
        readonly property string searchText: searchField.text.trim().toLowerCase()
        parent: picker
        x: 0
        y: picker.height + 4
        width: picker.width
        implicitHeight: Math.min(contentItem.implicitHeight + padding * 2, Math.max(120, Ui.appHeight * 0.5))
        margins: 12
        padding: 6
        modal: false
        // so Escape closes it and Tab and Space reach the rows, as in AppComboBox
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        onAboutToShow: searchField.text = ""

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.dur(150); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.95; to: 1.0; duration: Theme.dur(150); easing.type: Easing.OutCubic }
            }
        }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.dur(100) } }

        contentItem: ColumnLayout {
            spacing: 6
            AppTextField {
                id: searchField
                visible: listPopup.searchable
                focus: listPopup.searchable
                Layout.fillWidth: true
                fontSize: picker.fontSize
                placeholderText: qsTr("Search")
                showClearButton: true
                Keys.onEscapePressed: listPopup.close()
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitHeight: contentHeight
                focus: !listPopup.searchable
                model: listPopup.visible ? picker.model : null
                clip: true
                ScrollBar.vertical: AppScrollBar { width: 6 }

                // a row the search hides keeps its place at no height
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool on: picker.selected.indexOf(row.modelData.code) >= 0
                    readonly property bool matches: listPopup.searchText === ""
                                                    || String(row.modelData.name).toLowerCase().indexOf(listPopup.searchText) >= 0

                    width: ListView.view ? ListView.view.width : picker.width
                    height: matches ? Ui.controlHeight - 2 : 0
                    visible: matches

                    Rectangle {
                        anchors { fill: parent; topMargin: 1; bottomMargin: 1 }
                        radius: 8
                        color: rowHover.hovered ? Theme.accentMuted : row.on ? Theme.surfaceAlt : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.dur(90) } }
                    }

                    HoverHandler { id: rowHover }

                    AppCheckBox {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                        text: row.modelData.name
                        focus: row.index === 0
                        fontSize: picker.fontSize
                        onClicked: picker.toggled(row.modelData.code, !row.on)
                        Binding on checked { value: row.on }
                    }
                }
            }
        }

        background: Rectangle {
            color: Theme.surfaceRaised
            border.color: Theme.borderStrong
            border.width: 1
            radius: 12
        }
    }
}

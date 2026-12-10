pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ListRow {
    id: row

    property string title: ""
    property url cover
    property string line: ""
    property bool wide: false
    property var facts: []
    property int libraryType: -1
    property real progress: -1
    // its site is gone
    property bool missing: false
    property bool selecting: false
    readonly property MouseArea hand: area
    readonly property Shades pal: Ui.shadesOf(row)
    default property alias tail: end.data
    signal clicked(var mouse)
    signal ticked()

    // in a theme without lines between rows a finished one has a tick by its words instead
    readonly property bool ticks: Theme.look.plainRows && progress >= 1 && line !== ""
    lined: !Theme.look.plainRows

    hovered: hover.hovered
    implicitHeight: Ui.sp(wide ? 118 : 88)

    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    MouseArea {
        id: area
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        onClicked: mouse => row.clicked(mouse)
    }

    RowLayout {
        anchors { fill: parent; leftMargin: Ui.sp(4) + (row.skin?.inset ?? 0); rightMargin: Ui.sp(4) }
        spacing: Ui.sp(row.wide ? 20 : 14)

        Loader {
            active: row.selecting
            visible: active
            sourceComponent: AppCheckBox {
                focusPolicy: Qt.NoFocus
                Accessible.name: qsTr("Select %1").arg(row.title)
                // a click ticks the box by itself, and the page may refuse the change
                onClicked: { row.ticked(); checked = Qt.binding(() => row.selected) }
                checked: row.selected
            }
        }
        ShowItem {
            enabled: false
            readonly property real across: Math.round(parent.height * (row.wide ? 0.65 : 0.636))
            Layout.preferredWidth: across
            Layout.preferredHeight: Math.round(across * aspectRatio)
            aspectRatio: 78 / 56
            named: false
            showPlayAction: false
            showAddAction: false
            image.decodeWidth: Math.ceil(across * Screen.devicePixelRatio)
            showTitle: row.title
            showCover: row.cover
            opacity: row.missing ? 0.5 : 1
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Ui.sp(1)
            RowLayout {
                Layout.fillWidth: true
                spacing: Ui.sp(8)
                Text {
                    id: titleText
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    text: row.title
                    wrapMode: row.wide ? Text.Wrap : Text.NoWrap
                    maximumLineCount: row.wide ? 2 : 1
                    elide: Text.ElideRight
                    color: row.missing ? row.pal.soft : row.ink
                    font.pixelSize: Ui.tp(row.wide ? Theme.headingSize : Theme.nameSize)
                }
                AppIcon {
                    visible: row.libraryType >= 0
                    // a wrapped title takes the whole width, however short its lines
                    transform: Translate { x: Math.min(0, Math.ceil(titleText.contentWidth) - titleText.width) }
                    name: Ui.libraryTypeIcons[row.libraryType] ?? "library"
                    size: Ui.sp(15)
                    color: row.pal.sub
                    HoverHandler { id: listHover }
                    Loader {
                        active: listHover.hovered
                        sourceComponent: AppToolTip { parent: row; text: Ui.libraryTypeNames[row.libraryType] ?? ""; visible: true }
                    }
                }
                Item { Layout.fillWidth: true }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: row.line !== ""
                spacing: Ui.sp(7)
                Loader {
                    visible: active
                    active: row.ticks
                    Layout.preferredWidth: Ui.sp(16)
                    Layout.preferredHeight: Ui.sp(16)
                    sourceComponent: Skinned { part: "Seen"; control: row }
                }
                Text {
                    Layout.fillWidth: true
                    text: row.line
                    elide: Text.ElideRight
                    color: row.missing ? row.pal.bad : row.pal.sub
                    font.pixelSize: Ui.tp(Theme.metadataSize)
                }
            }
            ProgressLine {
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(row.wide ? 10 : 6)
                visible: row.progress >= 0 && !row.ticks
                progress: row.progress
            }
        }
        ColumnLayout {
            visible: row.facts.length > 0
            Layout.fillWidth: false
            Layout.preferredWidth: Math.min(Ui.sp(250), Math.round(row.width * 0.2))
            Layout.leftMargin: Ui.sp(16)
            spacing: Ui.sp(2)
            Repeater {
                // by number, so a row that is used again keeps its texts
                model: row.facts.length
                delegate: Text {
                    required property int index
                    readonly property string modelData: row.facts[index] ?? ""
                    Layout.fillWidth: true
                    text: modelData
                    wrapMode: Text.Wrap
                    maximumLineCount: index === 0 ? 2 : 1
                    elide: Text.ElideRight
                    color: row.missing && index === row.facts.length - 1 ? row.pal.bad : index === 0 ? row.ink : row.pal.sub
                    font.pixelSize: Ui.tp(index === 0 ? Theme.bodySize : Theme.metadataSize)
                }
            }
        }
        RowLayout { id: end; spacing: Ui.sp(6) }
    }
}

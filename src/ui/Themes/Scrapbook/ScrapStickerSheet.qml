pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: sheet
    readonly property var all: App.keepsakes.stickers
    readonly property int loose: all.filter(one => one.page === "").length
    readonly property real cell: Ui.sp(150)
    property bool dark: Theme.night
    readonly property var names: ({ browse: qsTr("Browse"), details: qsTr("A show's page"), library: qsTr("Library"), downloads: qsTr("Downloads"),
                                    history: qsTr("History"), statistics: qsTr("Statistics"), settings: qsTr("Settings"), logs: qsTr("Logs") })
    implicitHeight: all.length === 0 ? none.implicitHeight : how.implicitHeight + Ui.sp(10) + cells.implicitHeight

    Text {
        id: none
        visible: sheet.all.length === 0
        width: parent.width
        text: qsTr("Finish an episode and the first one comes")
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: Theme.textMuted
        font.pixelSize: Ui.tp(Theme.bodySize)
    }
    Text {
        id: how
        visible: sheet.all.length > 0
        width: parent.width
        text: qsTr("Drag one onto a page")
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: Theme.textPrimary
        font.pixelSize: Ui.tp(Theme.bodySize)
    }
    Flow {
        id: cells
        y: how.implicitHeight + Ui.sp(10)
        readonly property int across: Math.max(1, Math.floor(width / sheet.cell))
        width: parent.width
        Repeater {
            model: sheet.all
            Item {
                id: slot
                required property var modelData
                readonly property bool stuck: modelData.page !== ""
                width: Math.floor(cells.width / cells.across)
                height: sheet.cell
                ScrapPeel {
                    sticker: slot.modelData
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -Ui.sp(8)
                    gone: slot.stuck
                    dark: sheet.dark
                    turn: [-3, 2, -1, 3, 0, -2][slot.modelData.id % 6]
                    onTook: (at, grip) => Scenes.kept.board?.lift(sticker, at, grip)
                    onCarried: at => Scenes.kept.board?.move(at)
                    onDropped: at => Scenes.kept.board?.drop(at)
                }
                Rectangle {
                    visible: slot.stuck
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -Ui.sp(8)
                    width: Math.min(parent.width - Ui.sp(8), where.implicitWidth + Ui.sp(20))
                    height: where.implicitHeight + Ui.sp(8)
                    color: Scenes.inks(sheet.dark).tag
                    rotation: -2
                    antialiasing: true
                    border { width: 1; color: back.containsMouse ? Theme.textAccent : "transparent" }
                    Text {
                        id: where
                        anchors.centerIn: parent
                        width: parent.width - Ui.sp(10)
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: back.containsMouse ? qsTr("Take back") : sheet.names[slot.modelData.page.split(" ")[0]] ?? ""
                        color: Theme.textPrimary
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                    MouseArea {
                        id: back
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Take back")
                        Accessible.onPressAction: Scenes.kept.board?.back(slot.modelData)
                        onClicked: Scenes.kept.board?.back(slot.modelData)
                    }
                }
                Text {
                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                    width: parent.width - Ui.sp(8)
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: slot.modelData.title || slot.modelData.why && slot.modelData.kind === "episodes" && qsTr("%1 episodes").arg(slot.modelData.why)
                          || new Date(slot.modelData.at * 1000).toLocaleDateString(Qt.locale(), Locale.ShortFormat)
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
            }
        }
    }
}

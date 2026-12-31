import QtQuick
import QtQuick.Controls
import App

Item {
    id: strip

    readonly property var rows: App.library.ongoing
    readonly property var last: rows[0] ?? ({ link: "", title: "", cover: "", provider: "", watchState: "", episode: -1, total: 0,
                                              titled: true, episodeTitle: "", aired: 0, duration: 0, episodeProgress: 0 })
    // the keys came to one of its buttons
    signal reached()

    function details(row) {
        if (Ui.hasDetails(row.provider)) App.openShowInfo(row.link, row.provider, row.title, row.cover)
        else Ui.playHistory(row)
    }
    function openMenu(row, at) {
        const menu = rowMenu.made()
        menu.row = row
        if (at) menu.popup(at, 0, at.height + 4)
        else menu.popup()
    }

    Later {
        id: rowMenu
        anchors.fill: parent
        HistoryMenu {
            id: rowActions
            TextMenu.Separator {}
            Action {
                icon.name: "eye-off"
                text: qsTr("Hide Continue watching")
                onTriggered: {
                    App.settings.continueStrip = false
                    Ui.offerUndo(qsTr("Continue watching is hidden. Settings > Look brings it back."), () => App.settings.continueStrip = true)
                }
            }
        }
    }
    // the episode and how much of it is left; a long name gives way
    component Place: Item {
        id: place
        required property var show
        property color ink
        implicitWidth: episode.implicitWidth + rest.implicitWidth
        implicitHeight: rest.implicitHeight
        Text {
            id: episode
            width: Math.max(0, Math.min(implicitWidth, place.width - rest.implicitWidth))
            text: Ui.episodeLine(place.show)
            color: place.ink
            font.pixelSize: Ui.tp(Theme.bodySize)
            elide: Text.ElideRight
        }
        Text {
            id: rest
            readonly property string said: Ui.stateLine(place.show)
            x: episode.width
            text: (episode.text !== "" && said !== "" ? " · " : "") + said
            color: place.ink
            font.pixelSize: Ui.tp(Theme.bodySize)
        }
    }

    // a show beside the last one
    component Tile: AbstractButton {
        id: tile
        required property int index
        required property var strip
        readonly property var show: strip.rows[index + 1] ?? strip.last

        focusPolicy: Qt.TabFocus
        hoverEnabled: true
        Accessible.name: [Ui.playLabel(show), show.title, Ui.episodeLine(show), Ui.stateLine(show)].filter(part => part !== "").join(", ")
        onClicked: Ui.playHistory(show)
        onActiveFocusChanged: if (activeFocus) strip.reached()
        Keys.onPressed: event => {
            if (Ui.isMenuKey(event)) { strip.openMenu(show, tile); event.accepted = true }
            else Ui.clickOnEnter(event, tile)
        }
    }

    Keys.onPressed: event => {
        if (!Ui.isMenuKey(event)) return
        event.accepted = true
        openMenu(last, Window.activeFocusItem)
    }

    Skinned { anchors.fill: parent; part: "Strip"; control: strip }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

Skin {
    id: look
    required property ContinueStrip control
    readonly property ContinueStrip strip: control
    readonly property real tileWidth: Ui.sp(88)
    readonly property int beside: Math.max(0, Math.min(3, strip.rows.length - 1, Math.floor((width - Ui.sp(640)) / (tileWidth + Ui.sp(16)))))

    ShowItem {
        id: cover
        x: Ui.sp(34)
        y: Ui.sp(48)
        width: Ui.sp(118)
        height: Ui.sp(168)
        named: false
        showPlayAction: false
        showAddAction: false
        showTitle: look.strip.last.title
        showCover: look.strip.last.cover
        onImageClicked: mouse => mouse.button === Qt.RightButton ? look.strip.openMenu(look.strip.last, null) : look.strip.details(look.strip.last)
    }

    Item {
        id: slip
        Place.slip: true
        readonly property Shades shades: Theme.slip
        readonly property real pad: ground.skin?.inset ?? 0
        x: cover.x + cover.width + Ui.sp(22)
        y: Ui.sp(44)
        width: Math.min(Math.max(name.implicitWidth, place.implicitWidth, buttons.implicitWidth, Ui.sp(290)) + 2 * pad, (tiles.visible ? tiles.x - Ui.sp(24) : look.width - Ui.sp(34)) - x)
        height: words.implicitHeight + 2 * pad
        Skinned { id: ground; anchors.fill: parent; part: "Slip"; control: slip }

        Column {
            id: words
            anchors { fill: parent; margins: slip.pad }
            Text {
                text: qsTr("Continue watching")
                color: slip.shades.link
                font.pixelSize: Ui.tp(Theme.metadataSize)
            }
            Text {
                id: name
                width: Math.min(implicitWidth, parent.width)
                topPadding: Ui.sp(2)
                bottomPadding: Ui.sp(3)
                text: look.strip.last.title
                color: slip.shades.text
                font.pixelSize: Ui.tp(30)
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Ui.tp(22)
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
            }
            ContinueStrip.Place { id: place; width: parent.width; show: look.strip.last; ink: slip.shades.sub }
            Item { width: 1; height: Ui.sp(9) }
            ProgressLine {
                width: Math.min(Ui.sp(290), parent.width)
                // its room is kept, so that the buttons stand still as the show changes
                opacity: look.strip.last.watchState === "resume" ? 1 : 0
                progress: look.strip.last.episodeProgress
            }
            Item { width: 1; height: Ui.sp(13) }
            Row {
                id: buttons
                spacing: Ui.sp(10)
                AppButton {
                    iconName: "play"
                    text: Ui.resumeLabel(look.strip.last)
                    onClicked: Ui.playHistory(look.strip.last)
                    onActiveFocusChanged: if (activeFocus) look.strip.reached()
                }
                AppButton {
                    visible: Ui.hasDetails(look.strip.last.provider)
                    secondary: true
                    iconName: "details"
                    text: qsTr("Details")
                    onClicked: look.strip.details(look.strip.last)
                    onActiveFocusChanged: if (activeFocus) look.strip.reached()
                }
            }
        }
    }

    Item {
        id: tiles
        visible: look.beside > 0
        anchors { right: parent.right; rightMargin: Ui.sp(34) }
        // low enough that its heading stays under the window's buttons
        y: Math.max(Ui.barHeight + Ui.sp(26), look.height - row.height - Ui.sp(4))
        width: row.width
        height: row.height

        Skinned {
            id: head
            readonly property string shown: qsTr("Also started")
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.top; bottomMargin: Ui.sp(6) }
            part: "Label"
            control: head
        }
        Row {
            id: row
            spacing: Ui.sp(16)
            Repeater {
                model: look.beside
                delegate: AbstractButton {
                    id: tile
                    required property int index
                    readonly property var show: look.strip.rows[tile.index + 1] ?? look.strip.last

                    width: look.tileWidth
                    height: Ui.sp(156)
                    containmentMask: tileCover
                    focusPolicy: Qt.TabFocus
                    hoverEnabled: true
                    Accessible.name: [Ui.playLabel(show), show.title, Ui.episodeLine(show), Ui.stateLine(show)].filter(part => part !== "").join(", ")
                    onClicked: Ui.playHistory(tile.show)
                    onActiveFocusChanged: if (activeFocus) look.strip.reached()
                    Keys.onPressed: event => {
                        if (Ui.isMenuKey(event)) { look.strip.openMenu(tile.show, tile); event.accepted = true }
                        else Ui.clickOnEnter(event, tile)
                    }

                    contentItem: Item {
                        ShowItem {
                            id: tileCover
                            width: parent.width
                            height: Ui.sp(126)
                            aspectRatio: 126 / 88
                            named: false
                            showPlayAction: false
                            showAddAction: false
                            image.decodeWidth: 240
                            showTitle: tile.show.title
                            showCover: tile.show.cover
                            progress: tile.show.watchState === "resume" ? tile.show.episodeProgress : -1
                            keyed: tile.visualFocus
                            onImageClicked: mouse => mouse.button === Qt.RightButton ? look.strip.openMenu(tile.show, null) : Ui.playHistory(tile.show)
                        }
                        Skinned {
                            id: tag
                            readonly property string shown: Ui.episodeTag(tile.show) || Ui.playLabel(tile.show)
                            anchors { horizontalCenter: parent.horizontalCenter; top: tileCover.bottom; topMargin: Ui.sp(4) }
                            part: "Label"
                            control: tag
                        }
                    }
                    Loader {
                        active: tile.hovered || tile.visualFocus
                        sourceComponent: AppToolTip { parent: tile; text: tile.show.title; visible: true }
                    }
                }
            }
        }
    }
}

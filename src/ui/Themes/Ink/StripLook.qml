pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property ContinueStrip control
    readonly property ContinueStrip strip: control
    readonly property real lead: Ui.sp(Theme.look.lead)
    readonly property int beside: Math.max(0, Math.min(3, strip.rows.length - 1, Math.floor((width - tiles.x) / Ui.sp(96))))

    ShowItem {
        id: cover
        x: Ui.sp(46) - look.lead
        y: Ui.sp(50)
        width: Ui.sp(126)
        height: Ui.sp(180)
        aspectRatio: 180 / 126
        named: false
        showPlayAction: false
        showAddAction: false
        showTitle: look.strip.last.title
        showCover: look.strip.last.cover
        onImageClicked: mouse => mouse.button === Qt.RightButton ? look.strip.openMenu(look.strip.last, null) : look.strip.details(look.strip.last)
    }

    Column {
        x: cover.x + cover.width + Ui.sp(26)
        y: Ui.sp(50)
        width: Ui.sp(330)
        Text {
            text: qsTr("Continue watching")
            color: look.pal.sub
            font.pixelSize: Ui.tp(Theme.bodySize)
        }
        Text {
            width: Math.min(implicitWidth, parent.width)
            topPadding: Ui.sp(2)
            text: look.strip.last.title
            color: look.pal.text
            font.pixelSize: Ui.tp(33)
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Ui.tp(23)
            elide: Text.ElideRight
            Accessible.role: Accessible.Heading
        }
        ContinueStrip.Place { width: parent.width; show: look.strip.last; ink: look.pal.text }
        Item { width: 1; height: Ui.sp(11) }
        ProgressLine {
            width: Ui.sp(262)
            // its room is kept, so that the buttons stand still as the show changes
            opacity: look.strip.last.watchState === "resume" ? 1 : 0
            progress: look.strip.last.episodeProgress
        }
        Item { width: 1; height: Ui.sp(18) }
        Row {
            spacing: Ui.sp(26)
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

    Row {
        id: tiles
        x: Ui.sp(548) - look.lead
        y: Ui.sp(52)
        spacing: Ui.sp(16)
        Repeater {
            model: look.beside
            delegate: AbstractButton {
                id: tile
                required property int index
                readonly property var show: look.strip.rows[tile.index + 1] ?? look.strip.last
                property real come: 1
                function arrive() { if (Scenes.fresh()) coming.restart() }
                onVisibleChanged: if (visible) Qt.callLater(arrive)
                Component.onCompleted: Qt.callLater(arrive)
                SequentialAnimation {
                    id: coming
                    PropertyAction { target: tile; property: "come"; value: 0 }
                    PauseAnimation { duration: Theme.dur(60 + 60 * tile.index) }
                    NumberAnimation { target: tile; property: "come"; to: 1; duration: Theme.dur(240); easing.type: Easing.InOutQuad }
                }
                clip: come < 1
                width: Ui.sp(80)
                height: Ui.sp(178) * come
                containmentMask: small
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
                        id: small
                        width: parent.width
                        height: Ui.sp(120)
                        aspectRatio: 1.5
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
                    Text {
                        id: name
                        anchors { left: parent.left; right: parent.right; top: small.bottom; topMargin: Ui.sp(6) }
                        text: tile.show.title
                        color: tile.hovered ? look.pal.link : look.pal.text
                        style: Text.Outline
                        styleColor: Qt.alpha(look.pal.paper, 0.8)
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        lineHeight: 0.88
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Text {
                        anchors { left: parent.left; right: parent.right; top: name.bottom }
                        text: Ui.episodeTag(tile.show) || Ui.playLabel(tile.show)
                        color: look.pal.sub
                        style: Text.Outline
                        styleColor: Qt.alpha(look.pal.paper, 0.8)
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        elide: Text.ElideRight
                    }
                }
                Loader {
                    active: (tile.hovered || tile.visualFocus) && name.truncated
                    sourceComponent: AppToolTip { parent: tile; text: tile.show.title; visible: true }
                }
            }
        }
    }
}

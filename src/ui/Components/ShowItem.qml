pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: card

    property string showTitle: ""
    property string link: ""
    readonly property bool mended: link !== "" && Ui.mended.includes(link)
    property alias showCover: picture.source
    property alias image: picture
    readonly property alias inset: sheet.inset
    property real aspectRatio: Ui.coverAspect
    property int libraryType: -1
    property string badgeText: ""
    property int unseen: 0
    property bool done: false
    // new since the app was last here
    property bool fresh: false
    property string origin: ""
    property string byline: ""
    property bool bylineLink: false
    // the figure the list is sorted by, or a video's plays
    property string figureText: ""
    property string figureIcon: "play"
    property string uploadedText: ""
    // how much of the show is watched, or -1 where that is not said
    property real progress: -1
    property bool named: true
    // the lines a name may take: beside a note, one, as both share the room of two
    property int lines: under.said ? 1 : 2
    property bool selecting: false
    property bool selected: false
    property bool keyed: false
    property bool showPlayAction: true
    property bool showAddAction: true
    // Ctrl and a click picks it, so a poke takes Alt there
    property bool picks: false
    // on the poster, which alone takes a click
    readonly property bool hovered: hover.hovered && hover.point.position.y <= framed
    // where the picture's frame ends
    readonly property real framed: Math.round(width * aspectRatio)
    readonly property Item foot: under
    readonly property Text words: label
    // for a page whose cards are dragged
    readonly property MouseArea hand: area
    // on its way, or asked for in vain
    readonly property bool waiting: picture.loading
    readonly property bool bare: !picture.ready && !picture.loading

    // pressed long enough to go under
    property bool held: false

    signal imageClicked(var mouse)
    signal poked(real x, real y)
    signal playClicked()
    signal addClicked()
    signal bylineClicked()

    Accessible.role: Accessible.ListItem
    Accessible.name: [showTitle, badgeText, origin, libraryType >= 0 ? Ui.libraryTypeNames[libraryType] : ""].filter(part => part).join(", ")

    HoverHandler { id: hover }

    Item {
        id: sheet
        width: card.width
        height: card.framed + under.height
        readonly property real inset: Math.min(Ui.sp(Theme.look.cover.inset), Math.round(card.width * Theme.look.cover.insetShare))
        readonly property real lift: card.hovered && !card.selecting ? 1 : 0
        property real up: lift
        Behavior on up { NumberAnimation { duration: Theme.dur(200); easing.type: Easing.OutCubic } }
        rotation: (back.skin?.tilt ?? 0) * (1 - up)
        scale: 1 + (back.skin?.grow ?? 0) * up
        transform: Translate { y: (back.skin?.sink ?? 0) - Ui.sp(back.skin?.rise >= 0 ? back.skin.rise : 3) * sheet.up }

        Skinned { id: back; anchors.fill: parent; part: "CoverBack"; control: card }
        CoverImage {
            id: picture
            x: sheet.inset
            y: sheet.inset
            width: parent.width - 2 * sheet.inset
            height: card.framed - 2 * sheet.inset
            radius: 0
            // in steps, so a change of size seldom decodes it again
            decodeWidth: 180 * Math.max(2, Math.min(4, Math.ceil(width * Screen.devicePixelRatio / 180)))
        }
        Skinned { id: front; readonly property CoverFace face: item as CoverFace; anchors.fill: parent; part: "CoverFront"; control: card }

        Item {
            id: under
            readonly property real side: Ui.sp(Theme.look.cover.side)
            readonly property bool centred: Theme.look.cover.centred
            visible: card.named
            x: side
            y: card.framed
            width: parent.width - 2 * side
            height: card.named ? Ui.coverFoot + (said && card.lines > 1 ? Ui.coverNote : 0) : 0
            readonly property string noted: [card.badgeText, card.uploadedText].filter(part => part).join(" · ")
            readonly property bool said: card.figureText !== "" || card.byline !== "" || noted !== ""
            property bool bylit: false
            Loader {
                active: card.progress >= 0 && card.named
                x: sheet.inset - under.side
                y: Ui.sp(3)
                width: picture.width
                height: Ui.sp(4)
                sourceComponent: ProgressLine { progress: card.progress }
            }
            Text {
                id: label
                y: Ui.sp(8)
                width: parent.width
                readonly property bool cut: truncated || text !== card.showTitle
                text: card.named && width > 0 ? Ui.nameFor(card.showTitle, width) : ""
                color: front.face?.nameInk ?? Theme.textPrimary
                font.pixelSize: Ui.tp(Theme.bodySize)
                horizontalAlignment: under.centred ? Text.AlignHCenter : Text.AlignLeft
                wrapMode: Text.WordWrap
                maximumLineCount: card.lines
                elide: Text.ElideRight
            }
            Loader {
                id: note
                readonly property var words: item
                active: card.named && under.said
                y: label.y + label.height
                x: under.centred ? (under.width - width) / 2 : 0
                sourceComponent: Row {
                    id: line
                    readonly property real room: under.width - (figure.visible ? figure.width + spacing : 0)
                    readonly property string whole: more.cut ? under.noted : ""
                    readonly property Item by: author
                    spacing: Ui.sp(7)
                    Row {
                        id: figure
                        visible: card.figureText !== ""
                        spacing: Ui.sp(3)
                        AppIcon { visible: card.figureIcon !== ""; anchors.verticalCenter: parent.verticalCenter; name: card.figureIcon; size: Ui.tp(12); color: score.color }
                        Text { id: score; text: card.figureText; color: front.face?.noteInk ?? Theme.textMuted; font.pixelSize: Ui.tp(Theme.captionSize) }
                    }
                    Text {
                        id: author
                        visible: card.byline !== ""
                        width: Math.min(implicitWidth, more.visible ? Math.max(line.room - more.implicitWidth - line.spacing, line.room * 0.4) : line.room)
                        text: card.byline
                        elide: Text.ElideRight
                        color: under.bylit ? Theme.textAccent : score.color
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                    Text {
                        id: more
                        visible: text !== ""
                        width: Math.min(implicitWidth, author.visible ? line.room - author.width - line.spacing : line.room)
                        readonly property bool cut: truncated || text !== under.noted
                        readonly property real room: line.room - (author.visible ? Math.min(author.implicitWidth, line.room * 0.4) + line.spacing : 0)
                        // beside a figure or a name, what would be cut stays in the tip, the date first
                        text: {
                            void Ui.noteMetrics.font
                            return [under.noted, card.badgeText].find(said => Ui.noteMetrics.advanceWidth(said) < room) ?? (figure.visible || author.visible ? "" : card.badgeText)
                        }
                        elide: Text.ElideRight
                        color: score.color
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                }
            }
        }

        MouseArea {
            id: area
            width: parent.width
            height: card.framed
            // hidden, as a disabled one still shows its hand
            visible: card.enabled
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            pressAndHoldInterval: 700
            readonly property bool dragged: drag.active
            onDraggedChanged: card.held = false
            onClicked: mouse => {
                if (Theme.look.cover.pokes && mouse.button === Qt.LeftButton && (mouse.modifiers & (card.picks ? Qt.AltModifier : Qt.ControlModifier)))
                    card.poked(mouse.x, mouse.y)
                else
                    card.imageClicked(mouse)
            }
            onPressAndHold: mouse => {
                // a hold that shows nothing still ends in a click
                mouse.accepted = mouse.button === Qt.LeftButton && !card.selecting && App.settings.visitors && !Theme.reduceMotion
                card.held = mouse.accepted
            }
            onReleased: card.held = false
            onCanceled: card.held = false
        }

        // built under the pointer alone, as most cards never need it
        Loader {
            id: handy
            property bool lasting: false
            anchors.fill: parent
            active: hover.hovered || card.held || lasting
            sourceComponent: Item {
                id: extras
                readonly property bool lasting: keys.opacity > 0.01 || drowned.over > 0
                onLastingChanged: handy.lasting = lasting
                property bool come: false
                Component.onCompleted: come = true

                Loader {
                    id: drowned
                    readonly property bool shown: card.held && extras.come
                    property real over: 0
                    onShownChanged: {
                        way.to = shown ? 1 : 0
                        way.duration = Theme.dur(shown ? 1300 : 260)
                        way.easing.type = shown ? Easing.InOutSine : Easing.OutCubic
                        way.restart()
                    }
                    NumberAnimation { id: way; target: drowned; property: "over" }
                    anchors.fill: parent
                    active: over > 0
                    sourceComponent: SkeletonCard { aspectRatio: card.aspectRatio; held: drowned.over; cover: card.showCover }
                }
                MouseArea {
                    readonly property Item by: note.words?.by ?? null
                    readonly property bool lit: enabled && containsMouse
                    enabled: card.bylineLink && (by?.visible ?? false)
                    visible: enabled
                    x: under.x + note.x + (by?.x ?? 0)
                    y: under.y + note.y
                    width: by?.width ?? 0
                    height: by?.height ?? 0
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.bylineClicked()
                    onLitChanged: under.bylit = lit
                    Component.onDestruction: under.bylit = false
                }
                Row {
                    id: keys
                    anchors { right: parent.right; rightMargin: sheet.inset + Ui.sp(7); bottom: parent.bottom; bottomMargin: under.height + sheet.inset + Ui.sp(7) }
                    opacity: extras.come && card.hovered && !card.selecting && !card.held ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
                    spacing: Ui.sp(6)
                    IconButton {
                        visible: card.showPlayAction
                        size: "large"
                        implicitWidth: Ui.sp(34)
                        variant: "accent"
                        iconName: "play"
                        tip: qsTr("Play")
                        onClicked: card.playClicked()
                    }
                    IconButton {
                        visible: card.showAddAction
                        onPicture: true
                        size: "large"
                        implicitWidth: Ui.sp(34)
                        iconName: "plus"
                        tip: card.libraryType >= 0 ? qsTr("Move to list") : qsTr("Add to library")
                        onClicked: card.addClicked()
                    }
                }
                Loader {
                    id: hint
                    readonly property point at: hover.point.position
                    readonly property Item sign: front.face?.sign ?? null
                    readonly property bool onSign: sign?.visible && sign.contains(sign.mapFromItem(card, at)) || false
                    readonly property string says: onSign ? Ui.libraryTypeNames[card.libraryType] ?? ""
                                                 : card.named && at.y > card.framed ? [label.cut ? card.showTitle : "", note.words?.whole ?? "", card.origin].filter(part => part).join(" · ") : ""
                    active: hover.hovered && says !== ""
                    sourceComponent: AppToolTip { parent: card; text: hint.says; visible: true }
                }
            }
        }
    }
    property FocusRing ring: null
    onKeyedChanged: ring = Ui.lend(Ui.ring, sheet, keyed, ring)
}

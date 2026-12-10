pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: row
    required property CommentList thread
    required property Shades pal
    required property int index
    required property string author
    required property string avatar
    required property string html
    required property var pictures
    required property real postedAt
    required property string posted
    required property real likes
    required property int replyCount
    required property int depth
    required property bool open
    required property bool busy
    required property bool more
    required property bool pinned
    required property bool spoiler
    required property bool threadEnd
    required property bool replyFailed
    required property bool noReplies
    required property string commentId
    required property bool foreign
    required property string meaning
    required property bool translating
    required property string trouble
    property bool compact: false
    signal linkActivated(string link)
    signal pictureRequested(string url)

    // the view's record by comment, so a row scrolled away and back opens as it was left
    property var kept: ({})
    property bool revealed: kept[commentId + "/revealed"] === true
    property bool expanded: kept[commentId + "/expanded"] === true
    function keep(what, on) {
        kept[commentId + "/" + what] = on
        if (what === "revealed") revealed = on
        else expanded = on
    }
    readonly property bool topLevel: depth === 0
    // whether the theme puts comments in balloons (part Say), the best liked in its own
    readonly property bool says: !compact && Theme.look.balloons.drawn
    readonly property Measures.OfBalloon balloon: !says || !topLevel || more ? null : index === 0 && likes > 0 && !thread.newest ? Theme.look.balloons.best : Theme.look.balloons.each
    readonly property color paper: balloon ? pal.card : pal.paper
    readonly property real pad: Ui.sp(says ? 9 : compact ? 11 : 14)
    readonly property real topAvatar: Ui.sp(balloon ? balloon.face : says ? Theme.look.balloons.each.face : compact ? 32 : 46)
    readonly property real avatarSize: topLevel ? topAvatar : Ui.sp(compact ? 24 : 34)
    // the parent's picture centre, where the rail to its replies runs
    readonly property real railX: (says ? Ui.sp(Theme.look.balloons.each.face) : topAvatar) / 2 - 1
    readonly property real indent: topLevel ? 0 : topAvatar + body.spacing
    readonly property real padTop: topLevel ? pad : Ui.sp(6)
    readonly property real padBottom: threadEnd ? pad : Ui.sp(6)
    readonly property string when: postedAt > 0 ? App.results.uploadedText(postedAt, Math.floor(Ui.now / 1000), thread.language) : posted
    readonly property string likesText: App.results.viewsText(likes, thread.language)

    implicitHeight: padTop + (more ? moreRow.implicitHeight : body.implicitHeight) + padBottom
    Accessible.role: Accessible.ListItem
    Accessible.name: more ? qsTr("More replies")
                          : [author, when, spoiler && !revealed ? qsTr("Spoiler") : html.replace(/<[^>]*>/g, "")]
                            .join(", ")

    Rectangle {
        visible: !row.topLevel || (row.open && !row.threadEnd)
        x: row.railX
        y: row.topLevel ? row.padTop + row.avatarSize + Ui.sp(4) : 0
        width: 2
        height: row.height - y - (row.threadEnd ? row.padBottom : 0)
        color: row.pal.line
    }
    Rectangle { visible: row.threadEnd && !row.says; y: row.height - 1; width: row.width; height: 1; color: row.pal.rule }
    Loader {
        active: row.balloon !== null
        x: body.x + words.x - words.side
        y: body.y + words.y - Ui.sp(row.balloon?.above ?? 0)
        width: words.width + 2 * words.side
        height: words.height + Ui.sp((row.balloon?.above ?? 0) + (row.balloon?.below ?? 0))
        sourceComponent: Skinned { part: "Say"; control: row }
    }

    RowLayout {
        id: moreRow
        visible: row.more
        x: row.indent
        y: row.padTop
        spacing: 8
        LinkText {
            visible: !row.replyFailed
            text: qsTr("More replies")
            color: hovered ? row.pal.text : row.pal.link
            onClicked: row.thread.toggleReplies(row.index)
        }
        // built only when shown, as every row has them and a spinner draws on canvases
        Loader {
            active: row.replyFailed
            visible: active
            sourceComponent: ReplyFailure { onRetry: row.thread.toggleReplies(row.index) }
        }
        Loader {
            active: row.busy
            visible: active
            Layout.preferredWidth: Ui.sp(16)
            Layout.preferredHeight: Ui.sp(16)
            sourceComponent: AppSpinner { running: true }
        }
    }

    RowLayout {
        id: body
        visible: !row.more
        x: row.indent
        y: row.padTop
        width: row.width - x
        spacing: Ui.sp(row.says ? Theme.look.balloons.gap : row.compact ? 10 : 15)

        Avatar {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: row.avatarSize
            Layout.preferredHeight: row.avatarSize
            source: row.avatar
            name: row.author
        }

        ColumnLayout {
            id: words
            readonly property real side: Ui.sp(row.balloon?.side ?? 0)
            Layout.fillWidth: row.balloon === null
            Layout.preferredWidth: row.balloon ? Math.min(Ui.sp(row.balloon.wide), body.width - row.avatarSize - body.spacing) - 2 * side : -1
            Layout.leftMargin: side
            Layout.rightMargin: side
            Layout.topMargin: Ui.sp(row.balloon?.above ?? 0)
            Layout.bottomMargin: Ui.sp(row.balloon?.below ?? 0)
            spacing: Ui.sp(3)

            RowLayout {
                Layout.fillWidth: true
                spacing: Ui.sp(9)
                // the name gives way first; whole pixels, or rounding down cuts its last letter
                Text {
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    Layout.minimumWidth: Math.min(Math.ceil(implicitWidth), Ui.sp(48))
                    text: row.author
                    textFormat: Text.PlainText
                    color: row.pal.text
                    font.pixelSize: Ui.tp(Theme.bodySize)
                    elide: Text.ElideRight
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: {
                            authorMenu.active = true
                            const menu = authorMenu.item as LabelMenu
                            menu.show(row.author)
                        }
                    }
                    Loader { id: authorMenu; active: false; sourceComponent: LabelMenu {} }
                }
                Meta { Layout.minimumWidth: implicitWidth; text: row.when }
                Meta { visible: row.pinned; iconName: "pin"; text: qsTr("Pinned"); color: row.pal.link }
                Item { Layout.fillWidth: true }
            }

            LinkText {
                visible: row.spoiler && !row.revealed
                text: qsTr("Spoiler · Show")
                color: hovered ? row.pal.text : row.pal.warn
                onClicked: row.keep("revealed", true)
            }

            Item {
                id: bodyBox
                readonly property real lineHeight: bodyText.lineCount > 0 ? bodyText.contentHeight / bodyText.lineCount : 0
                // folding saves at least two lines, or it shows whole
                readonly property bool long: bodyText.lineCount > 10
                readonly property bool folded: long && !row.expanded
                Layout.fillWidth: true
                visible: row.html !== "" && (!row.spoiler || row.revealed)
                implicitHeight: folded ? lineHeight * 8 : bodyText.implicitHeight
                clip: true

                RichText {
                    id: bodyText
                    width: parent.width
                    // TextEdit has no link colour of its own
                    text: "<style>a { color: " + row.pal.link + "; }</style>" + row.html
                    opensLinks: false
                    color: row.pal.text
                    font.pixelSize: Ui.tp(row.balloon?.size ?? Theme.bodySize)
                    onLinkActivated: link => row.linkActivated(link)
                }
                Rectangle {
                    visible: bodyBox.folded
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: bodyBox.lineHeight * 1.5
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.alpha(row.paper, 0) }
                        GradientStop { position: 1.0; color: row.paper }
                    }
                    // the fade reads as the start of More, so it opens the comment too
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: row.keep("expanded", true)
                    }
                }
            }

            LinkText {
                visible: bodyBox.long && bodyBox.visible
                text: row.expanded ? qsTr("Less") : qsTr("More")
                color: hovered ? row.pal.text : row.pal.link
                onClicked: row.keep("expanded", !row.expanded)
            }

            Flow {
                Layout.fillWidth: true
                visible: row.pictures.length > 0 && (!row.spoiler || row.revealed)
                spacing: 6
                Repeater {
                    model: row.pictures
                    delegate: AbstractButton {
                        id: thumb
                        required property string modelData
                        visible: thumbImage.status === Image.Ready || (thumbImage.tries === 0 && thumbImage.status !== Image.Error)
                        width: Ui.sp(96)
                        height: Ui.sp(96)
                        focusPolicy: Qt.TabFocus
                        Accessible.name: qsTr("View picture")
                        Keys.onPressed: event => Ui.clickOnEnter(event, thumb)
                        onClicked: row.pictureRequested(thumb.modelData)
                        background: Rectangle {
                            color: row.pal.tint
                            border.color: row.pal.line
                            Picture {
                                id: thumbImage
                                property int tries: 0
                                anchors { fill: parent; margins: 1 }
                                source: again.running ? "" : thumb.modelData
                                onStatusChanged: if (status === Image.Error && ++tries < 3) again.start()
                                Timer { id: again; interval: 3000 }
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                                clip: true
                                sourceSize: Qt.size(192, 192)
                            }
                        }
                        Place.pointer: Qt.PointingHandCursor
                        FocusRing { shown: thumb.visualFocus }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: row.meaning !== "" && bodyBox.visible
                topPadding: Ui.sp(3)
                leftPadding: Ui.sp(11)
                text: row.meaning
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: row.pal.sub
                font.pixelSize: bodyText.font.pixelSize
                Rectangle { y: Ui.sp(4); width: 2; height: parent.height - y; color: row.pal.line }
            }

            Flow {
                Layout.fillWidth: true
                topPadding: Ui.sp(row.compact ? 2 : 5)
                spacing: Ui.sp(20)
                visible: row.likes > 0 || row.replyCount > 0 && row.topLevel || row.foreign || row.busy || row.replyFailed
                Meta { visible: row.likes > 0; iconName: "thumbs-up"; text: row.likesText; size: Theme.captionSize }
                IconLink {
                    visible: row.replyCount > 0 && row.topLevel && !row.replyFailed && !row.noReplies
                    iconName: "message-circle"
                    text: row.open ? qsTr("Hide replies")
                                   : row.replyCount === 1 ? qsTr("1 reply") : qsTr("%1 replies").arg(row.replyCount)
                    onClicked: row.thread.toggleReplies(row.index)
                }
                Text {
                    visible: row.noReplies
                    text: qsTr("The site sends no replies here.")
                    color: row.pal.sub
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
                IconLink {
                    visible: row.foreign && row.meaning === "" && bodyBox.visible
                    iconName: "translate"
                    text: row.trouble || (row.translating ? qsTr("Translating…") : qsTr("Translate"))
                    onClicked: row.thread.translate(row.index)
                }
                Loader {
                    active: row.replyFailed
                    visible: active
                    sourceComponent: ReplyFailure { onRetry: row.thread.toggleReplies(row.index) }
                }
                Loader {
                    active: row.busy
                    visible: active
                    width: Ui.sp(16)
                    height: width
                    sourceComponent: AppSpinner { running: true }
                }
            }
        }
        Item { visible: row.balloon !== null; Layout.fillWidth: true }
    }

    component IconLink: LinkText {
        id: act
        property string iconName
        leftPadding: Ui.sp(22)
        color: hovered ? row.pal.link : row.pal.sub
        AppIcon { anchors.verticalCenter: parent.verticalCenter; name: act.iconName; size: Ui.sp(16); color: act.color }
    }
    component Meta: Row {
        id: meta
        property string iconName: ""
        property string text: ""
        property color color: row.pal.sub
        property int size: Theme.captionSize
        spacing: Ui.sp(6)
        AppIcon {
            visible: meta.iconName !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: meta.iconName
            size: Ui.sp(meta.size + 1)
            color: meta.color
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: meta.text
            color: meta.color
            font.pixelSize: Ui.tp(meta.size)
        }
    }

    component ReplyFailure: Row {
        id: failure
        signal retry()
        spacing: 8
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Could not load replies.")
            color: row.pal.sub
            font.pixelSize: Ui.tp(Theme.captionSize)
        }
        LinkText {
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Retry")
            color: hovered ? row.pal.text : row.pal.link
            onClicked: failure.retry()
        }
    }
}

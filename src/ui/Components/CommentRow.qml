pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

// one comment, a reply under one, or a More replies row; each draws its share of its thread's card
Item {
    id: row
    required property CommentList thread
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
    required property string commentId
    // the player sidebar's denser look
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
    readonly property real pad: compact ? Ui.sp(10) : Ui.sp(12)
    readonly property real topAvatar: compact ? Ui.sp(28) : Ui.sp(36)
    readonly property real avatarSize: topLevel ? topAvatar : compact ? Ui.sp(22) : Ui.sp(28)
    // the parent's picture centre, where the rail to its replies runs
    readonly property real railX: pad + topAvatar / 2 - 1
    readonly property real indent: topLevel ? 0 : topAvatar + body.spacing
    readonly property real padTop: topLevel ? pad : Ui.sp(6)
    readonly property real padBottom: threadEnd ? pad : Ui.sp(6)
    readonly property real gap: threadEnd ? Ui.sp(10) : 0
    // in the site's language, as its counts are
    readonly property string when: postedAt > 0 ? App.explorer.uploadedText(postedAt, Math.floor(Ui.now / 1000), thread.language) : posted
    readonly property string likesText: App.explorer.viewsText(likes, thread.language)

    implicitHeight: padTop + (more ? moreRow.implicitHeight : body.implicitHeight) + padBottom + gap
    Accessible.role: Accessible.ListItem
    Accessible.name: more ? qsTr("More replies")
                          : [author, when, spoiler && !revealed ? qsTr("Spoiler") : html.replace(/<[^>]*>/g, "")]
                            .join(", ")

    // rows draw slices of one card per thread, so only its ends are rounded
    Item {
        width: row.width
        height: row.height - row.gap
        clip: true
        Rectangle {
            readonly property real over: 2 * radius
            width: parent.width
            y: row.topLevel ? 0 : -over
            height: parent.height + (row.topLevel ? 0 : over) + (row.threadEnd ? 0 : over)
            radius: 12
            color: Theme.surface
            border.color: Theme.border
            border.width: 1
        }
        Rectangle {
            visible: !row.topLevel || (row.open && !row.threadEnd)
            x: row.railX
            y: row.topLevel ? row.padTop + row.avatarSize + Ui.sp(4) : 0
            width: 2
            height: parent.height - y - (row.threadEnd ? row.padBottom : 0)
            radius: 1
            color: Theme.border
        }
    }

    RowLayout {
        id: moreRow
        visible: row.more
        x: row.pad + row.indent
        y: row.padTop
        spacing: 8
        LinkText {
            visible: !row.replyFailed
            text: qsTr("More replies")
            color: hovered ? Theme.textPrimary : Theme.textAccent
            onClicked: row.thread.toggleReplies(row.index)
        }
        // built only when shown: every row has them, and a spinner draws on canvases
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
        x: row.pad + row.indent
        y: row.padTop
        width: row.width - x - row.pad
        spacing: row.compact ? 8 : 10

        Avatar {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: row.avatarSize
            Layout.preferredHeight: row.avatarSize
            source: row.avatar
            name: row.author
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                // the name gives way before the date; whole pixels, or a fraction rounded down cuts its last letter
                Text {
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    Layout.minimumWidth: Math.min(Math.ceil(implicitWidth), Ui.sp(48))
                    text: row.author
                    color: Theme.textPrimary
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    font.weight: Font.DemiBold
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
                Meta {
                    visible: !row.compact
                    Layout.minimumWidth: implicitWidth
                    text: row.when
                }
                Item { Layout.fillWidth: true; visible: !row.compact }
                Loader {
                    active: row.pinned && !row.compact
                    visible: active
                    sourceComponent: Chip {
                        compact: true
                        iconName: "pin"
                        label: qsTr("Pinned")
                    }
                }
                Meta {
                    visible: row.likes > 0 && !row.compact
                    iconName: "thumbs-up"
                    text: row.likesText
                }
            }

            // the sidebar's narrow rows give the name a line of its own, the rest wrapping under it
            Flow {
                visible: row.compact
                Layout.fillWidth: true
                spacing: 10
                Meta { text: row.when }
                Meta { visible: row.likes > 0; iconName: "thumbs-up"; text: row.likesText }
                Meta { visible: row.pinned; iconName: "pin"; text: qsTr("Pinned"); color: Theme.textAccent }
            }

            LinkText {
                visible: row.spoiler && !row.revealed
                text: qsTr("Spoiler · Show")
                color: hovered ? Theme.textPrimary : Theme.textWarning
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
                    text: "<style>a { color: " + Theme.textAccent + "; }</style>" + row.html
                    opensLinks: false
                    color: Theme.textPrimary
                    font.pixelSize: row.compact ? Ui.sp(Theme.compactSize) : Ui.sp(Theme.bodySize)
                    onLinkActivated: link => row.linkActivated(link)
                }
                Rectangle {
                    visible: bodyBox.folded
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: bodyBox.lineHeight * 1.5
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.alpha(Theme.surface, 0) }
                        GradientStop { position: 1.0; color: Theme.surface }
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
                Layout.alignment: Qt.AlignHCenter
                text: row.expanded ? qsTr("Less") : qsTr("More")
                color: hovered ? Theme.textPrimary : Theme.textAccent
                font.weight: Font.DemiBold
                onClicked: row.keep("expanded", !row.expanded)
            }

            Flow {
                Layout.fillWidth: true
                visible: row.pictures.length > 0 && (!row.spoiler || row.revealed)
                spacing: 6
                Repeater {
                    model: row.pictures
                    delegate: Rectangle {
                        id: thumb
                        required property string modelData
                        // a picture the site no longer serves leaves no empty box
                        visible: thumbImage.status !== Image.Error
                        width: Ui.sp(96)
                        height: Ui.sp(96)
                        radius: 8
                        color: Theme.surfaceDeep
                        border.color: Theme.border
                        clip: true
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("View picture")
                        Image {
                            id: thumbImage
                            anchors.fill: parent
                            anchors.margins: 1
                            source: thumb.modelData
                            asynchronous: true
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(192, 192)
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: row.pictureRequested(thumb.modelData)
                        }
                    }
                }
            }

            RowLayout {
                spacing: 14
                visible: (row.replyCount > 0 && row.topLevel) || row.busy || row.replyFailed
                LinkText {
                    visible: row.replyCount > 0 && row.topLevel && !row.replyFailed
                    text: row.open ? qsTr("Hide replies")
                                   : row.replyCount === 1 ? qsTr("1 reply") : qsTr("%1 replies").arg(row.replyCount)
                    color: hovered ? Theme.textPrimary : Theme.textAccent
                    onClicked: row.thread.toggleReplies(row.index)
                }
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
        }
    }

    // an icon and its words on a comment's date line
    component Meta: Row {
        id: meta
        property string iconName: ""
        property string text: ""
        property color color: Theme.textMuted
        spacing: 4
        AppIcon {
            visible: meta.iconName !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: meta.iconName
            size: Ui.sp(14)
            color: meta.color
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: meta.text
            color: meta.color
            font.pixelSize: Ui.sp(Theme.captionSize)
        }
    }

    component ReplyFailure: Row {
        id: failure
        signal retry()
        spacing: 8
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Could not load replies.")
            color: Theme.textMuted
            font.pixelSize: Ui.sp(Theme.captionSize)
        }
        LinkText {
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Retry")
            color: hovered ? Theme.textPrimary : Theme.textAccent
            onClicked: failure.retry()
        }
    }
}

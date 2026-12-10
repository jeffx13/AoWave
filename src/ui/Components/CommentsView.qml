pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

// with scrolls off it grows inside a page, which calls thread.loadMore() at its end
Item {
    id: comments
    required property CommentList thread
    property bool scrolls: true
    property bool compact: false
    property bool showCount: true
    property Component threadControl: null
    signal seekRequested(real seconds)
    readonly property Shades pal: Ui.shadesOf(comments)
    implicitHeight: column.implicitHeight
    // spoilers shown and long comments opened, by comment
    readonly property var kept: ({})
    // inside a page the rows are built a few a frame, the earlier ones first
    property int built: 0
    readonly property bool building: !scrolls && built < threadRows.count
    onThreadChanged: built = 0
    onVisibleChanged: if (!visible) pictureView.kept?.close()
    Connections { target: comments.thread; function onModelAboutToBeReset() { comments.built = 0 } }

    // a comment is anyone's text, so only a web link leaves the app
    function openLink(link) {
        if (link.startsWith("seek:")) comments.seekRequested(Number(link.slice(5)))
        else if (/^https?:\/\//i.test(link)) Qt.openUrlExternally(link)
    }

    Component {
        id: rowComponent
        CommentRow {
            thread: comments.thread
            compact: comments.compact
            pal: comments.pal
            kept: comments.kept
            width: parent ? parent.width : 0
            onLinkActivated: link => comments.openLink(link)
            onPictureRequested: url => pictureView.made().show(url)
        }
    }

    Component {
        id: footerComponent
        Item {
            width: parent ? parent.width : 0
            height: comments.thread.loading || comments.thread.error !== "" || comments.thread.empty ? Ui.sp(56) : Ui.sp(8)
            AppSpinner {
                anchors.centerIn: parent
                width: Ui.sp(26)
                height: width
                visible: comments.thread.loading
                running: visible
            }
            Text {
                anchors.centerIn: parent
                visible: comments.thread.empty
                text: comments.thread.reviews ? qsTr("No reviews yet") : qsTr("No comments yet")
                color: comments.pal.sub
                font.pixelSize: Ui.tp(Theme.bodySize)
            }
            RowLayout {
                anchors.centerIn: parent
                visible: !comments.thread.loading && comments.thread.error !== ""
                spacing: 10
                Text {
                    text: comments.thread.reviews ? qsTr("Could not load reviews.") : qsTr("Could not load comments.")
                    color: comments.pal.sub
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
                AppButton {
                    compact: true
                    secondary: true
                    text: qsTr("Retry")
                    onClicked: comments.thread.retry()
                }
            }
        }
    }

    ColumnLayout {
        id: column
        anchors.fill: parent
        spacing: 8

        GridLayout {
            id: header
            // each part's own test, never its visible, which a hidden header hides too
            readonly property bool sorts: comments.thread.canSort
            readonly property real oneLine: (comments.showCount ? countLabel.implicitWidth + columnSpacing : 0)
                                            + (threadTools.active ? threadTools.implicitWidth + columnSpacing : 0)
                                            + (sorts ? order.implicitWidth : 0)
            visible: comments.showCount || threadTools.active || sorts
            Layout.fillWidth: true
            // the view's width, since a stacked grid is only as wide as its widest part
            columns: oneLine <= comments.width ? 3 : 1
            columnSpacing: Ui.sp(10)
            rowSpacing: Ui.sp(5)

            Segmented {
                id: order
                visible: header.sorts
                parts: [{ key: "hot", label: qsTr("Hot"), icon: "flame" }, { key: "latest", label: qsTr("Latest"), icon: "clock" }]
                current: comments.thread.newest ? "latest" : "hot"
                onPicked: key => comments.thread.newest = key === "latest"
            }
            // off without a control, or the box of one it held before would still take a line
            Loader {
                id: threadTools
                active: comments.threadControl !== null
                visible: active
                sourceComponent: comments.threadControl
            }
            Text {
                id: countLabel
                readonly property string count: comments.thread.total.toLocaleString(Qt.locale(), "f", 0)
                visible: comments.showCount
                text: comments.thread.reviews
                      ? (comments.thread.total === 1 ? qsTr("1 review")
                         : comments.thread.total > 1 ? qsTr("%1 reviews").arg(count) : qsTr("Reviews"))
                      : (comments.thread.total === 1 ? qsTr("1 comment")
                         : comments.thread.total > 1 ? qsTr("%1 comments").arg(count) : qsTr("Comments"))
                Layout.fillWidth: true
                horizontalAlignment: header.columns > 1 ? Text.AlignRight : Text.AlignLeft
                color: comments.pal.sub
                font.pixelSize: Ui.tp(Theme.captionSize)
                elide: Text.ElideRight
            }
        }

        ListView {
            id: rows
            visible: comments.scrolls
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: comments.scrolls ? comments.thread : null
            delegate: rowComponent
            footer: footerComponent
            clip: true
            // each row draws the line and the room after its thread
            spacing: 0
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: AppScrollBar {
                parent: comments
                x: rows.x + rows.width + Ui.sp(2)
                y: rows.y
                height: rows.height
            }
            // atYEnd stays true on a short page, so height pages on too, later as the footer is mid-write
            function pageOn() { if (atYEnd && comments.thread.hasMore) comments.thread.loadMore() }
            onAtYEndChanged: Qt.callLater(pageOn)
            onContentHeightChanged: Qt.callLater(pageOn)
        }

        Column {
            visible: !comments.scrolls
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                id: threadRows
                model: comments.scrolls ? null : comments.thread
                delegate: Loader {
                    id: slot
                    required property var model
                    required property int index
                    // stays built once its turn has come
                    property bool due: false
                    readonly property bool next: index <= comments.built + 2
                    onNextChanged: if (next) due = true
                    Component.onCompleted: if (next) due = true
                    width: parent ? parent.width : 0
                    active: due
                    asynchronous: true
                    onLoaded: comments.built = Math.max(comments.built, index + 1)
                    sourceComponent: CommentRow {
                        thread: comments.thread
                        compact: comments.compact
                        pal: comments.pal
                        kept: comments.kept
                        index: slot.index
                        author: slot.model.author
                        avatar: slot.model.avatar
                        html: slot.model.html
                        pictures: slot.model.pictures
                        postedAt: slot.model.postedAt
                        posted: slot.model.posted
                        likes: slot.model.likes
                        replyCount: slot.model.replyCount
                        depth: slot.model.depth
                        open: slot.model.open
                        busy: slot.model.busy
                        more: slot.model.more
                        pinned: slot.model.pinned
                        spoiler: slot.model.spoiler
                        threadEnd: slot.model.threadEnd
                        replyFailed: slot.model.replyFailed
                        noReplies: slot.model.noReplies
                        commentId: slot.model.commentId
                        foreign: slot.model.foreign
                        meaning: slot.model.meaning
                        translating: slot.model.translating
                        trouble: slot.model.trouble
                        onLinkActivated: link => comments.openLink(link)
                        onPictureRequested: url => pictureView.made().show(url)
                    }
                }
            }
        }

        Loader {
            visible: !comments.scrolls
            Layout.fillWidth: true
            sourceComponent: comments.scrolls ? null : footerComponent
        }
    }

    Later {
        id: pictureView
        anchors.fill: parent
        AppPopup {
            id: viewer
            property string source: ""
            function show(url) {
                source = url
                open()
            }
            parent: Overlay.overlay
            anchors.centerIn: parent
            modal: true
            focus: true
            padding: 8
            // its size from the start, not the picture's once that has come
            width: Ui.appWidth > 0 ? Ui.appWidth * 0.8 : 1000
            height: Ui.appHeight > 0 ? Ui.appHeight * 0.85 : 800
            contentItem: Picture {
                id: full
                source: viewer.source
                asynchronous: true
                fillMode: implicitWidth > width || implicitHeight > height ? Image.PreserveAspectFit : Image.Pad
                // off on error, where the link would share its click
                TapHandler { enabled: full.status !== Image.Error; onTapped: viewer.close() }
                AppSpinner { anchors.centerIn: parent; visible: running; running: full.status === Image.Loading }
                Column {
                    anchors.centerIn: parent
                    visible: full.status === Image.Error
                    spacing: 6
                    Text {
                        text: qsTr("Could not load the picture.")
                        color: Theme.textPrimary
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                    LinkText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: qsTr("Try again")
                        onClicked: {
                            const url = viewer.source
                            viewer.source = ""
                            viewer.source = url
                        }
                    }
                }
            }
        }
    }
}

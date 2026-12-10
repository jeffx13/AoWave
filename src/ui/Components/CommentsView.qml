pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

// a thread's comments, top first with newest a click away, each one's replies folded under it;
// scrolls on its own, or with scrolls off grows inside a page that calls thread.loadMore() at its end
Item {
    id: comments
    required property CommentList thread
    property bool scrolls: true
    // the player sidebar's denser rows, under a tab that already names the count
    property bool compact: false
    property bool showCount: true
    // a control that picks the thread, beside the order
    property Component threadControl: null
    signal seekRequested(real seconds)
    implicitHeight: column.implicitHeight
    // spoilers shown and long comments opened, by comment
    readonly property var kept: ({})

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
            kept: comments.kept
            width: (parent ? parent.width : 0) - (comments.scrolls ? Ui.sp(Theme.scrollbarGutter) : 0)
            onLinkActivated: link => comments.openLink(link)
            onPictureRequested: url => pictureView.show(url)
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
                color: Theme.textMuted
                font.pixelSize: Ui.sp(Theme.compactSize)
            }
            RowLayout {
                anchors.centerIn: parent
                visible: !comments.thread.loading && comments.thread.error !== ""
                spacing: 10
                Text {
                    text: comments.thread.reviews ? qsTr("Could not load reviews.") : qsTr("Could not load comments.")
                    color: Theme.textMuted
                    font.pixelSize: Ui.sp(Theme.compactSize)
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

        // the count, then the thread and the order beside it, one under another when they do not fit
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

            Text {
                id: countLabel
                readonly property string count: comments.thread.total.toLocaleString(Qt.locale(), "f", 0)
                visible: comments.showCount
                text: comments.thread.reviews
                      ? (comments.thread.total === 1 ? qsTr("1 review")
                         : comments.thread.total > 1 ? qsTr("%1 reviews").arg(count) : qsTr("Reviews"))
                      : (comments.thread.total === 1 ? qsTr("1 comment")
                         : comments.thread.total > 1 ? qsTr("%1 comments").arg(count) : qsTr("Comments"))
                color: Theme.textAccent
                font.pixelSize: Ui.sp(Theme.labelSize)
                font.bold: true
                elide: Text.ElideRight
            }
            // off without a control, or the box of one it held before would still take a line
            Loader {
                id: threadTools
                active: comments.threadControl !== null
                visible: active
                sourceComponent: comments.threadControl
            }
            Segmented {
                id: order
                visible: header.sorts
                parts: [{ key: "hot", label: qsTr("Hot"), icon: "flame" }, { key: "latest", label: qsTr("Latest"), icon: "clock" }]
                current: comments.thread.newest ? "latest" : "hot"
                onPicked: key => comments.thread.newest = key === "latest"
            }
        }

        ListView {
            visible: comments.scrolls
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: comments.scrolls ? comments.thread : null
            delegate: rowComponent
            footer: footerComponent
            clip: true
            // each row draws its thread's card and the gap after it
            spacing: 0
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: AppScrollBar { barOpacity: 0.4 }
            // a page that fits keeps atYEnd true, so its height pages on too, later as the footer is mid-write
            function pageOn() { if (atYEnd && comments.thread.hasMore) comments.thread.loadMore() }
            onAtYEndChanged: Qt.callLater(pageOn)
            onContentHeightChanged: Qt.callLater(pageOn)
        }

        Column {
            visible: !comments.scrolls
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                model: comments.scrolls ? null : comments.thread
                delegate: rowComponent
            }
        }

        Loader {
            visible: !comments.scrolls
            Layout.fillWidth: true
            sourceComponent: comments.scrolls ? null : footerComponent
        }
    }

    AppPopup {
        id: pictureView
        property string source: ""
        function show(url) {
            source = url
            open()
        }
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        padding: 8
        width: Math.min(Ui.appWidth > 0 ? Ui.appWidth * 0.8 : 1000, Math.max(Ui.sp(200), full.implicitWidth + 16))
        height: Math.min(Ui.appHeight > 0 ? Ui.appHeight * 0.85 : 800, Math.max(Ui.sp(200), full.implicitHeight + 16))
        contentItem: Image {
            id: full
            source: pictureView.source
            asynchronous: true
            fillMode: Image.PreserveAspectFit
            TapHandler { onTapped: pictureView.close() }
        }
    }
}

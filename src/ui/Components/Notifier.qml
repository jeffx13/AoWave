pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

AppPopup {
    id: notifier

    signal logsRequested()

    property var errors: []
    property int current: 0
    property url cover
    readonly property var shown: errors.length > 0 ? errors[Math.min(current, errors.length - 1)] : ({ header: "", message: "", action: "" })
    // what a program or a site answered follows an empty line
    readonly property int split: shown.message.indexOf("\n\n")
    readonly property bool lengthy: split < 0 && shown.message.length > 600
    readonly property string said: lengthy ? "" : split < 0 ? shown.message : shown.message.slice(0, split)
    readonly property string detail: lengthy ? shown.message : split < 0 ? "" : shown.message.slice(split + 2).trim()

    property bool closing: false
    onAboutToHide: closing = true
    onAboutToShow: {
        closing = false
        away = 0
        if (folded) held = folded = false
    }
    // errors that came in picture-in-picture, shown once the window is back
    property bool held: false
    // folded away by the bell, as a theme's frame may do to a short one after folds ms
    property bool folded: false
    readonly property bool folds: frame.folds > 0
    // what the small player takes of the corner, and what a note there takes with it
    property real lift: 0
    readonly property real footRoom: frame.place === "corner" && visible ? lift + height + Ui.sp(24) : 0
    // the middle of the button it goes to
    property point home
    property real away: 0
    SequentialAnimation {
        id: fold
        NumberAnimation { target: notifier; property: "away"; to: 1; duration: Theme.dur(300); easing.type: Easing.InQuad }
        ScriptAction {
            script: {
                notifier.held = notifier.folded = true
                notifier.close()
            }
        }
    }
    Timer { interval: notifier.frame.folds; running: notifier.folds && notifier.opened && !over.hovered && !notifier.mending; onTriggered: fold.restart() }
    function show(message, header, action) {
        if (fold.running) {
            fold.stop()
            away = 0
        }
        if ((closing || !visible) && !held) {
            errors = []
            current = 0
        }
        let at = errors.findIndex(e => e.header === header && e.message === message)
        // Playlist::retry holds the newest failure alone
        if (action) retries = header + "\n" + (message || qsTr("An error has occurred."))
        if (at >= 0 && !folded) return
        if (at < 0) errors = errors.concat([{ header: header, message: message || qsTr("An error has occurred."), action: action ?? "" }]).slice(-20)
        if (folded) current = at < 0 ? errors.length - 1 : at
        if ((Ui.pipMode || Ui.covered) && !visible) {
            held = true
            folded = false
            if (Ui.pipMode && Ui.mpv) Ui.mpv.showText(qsTr("%1. Leave picture-in-picture for details.").arg(header || qsTr("Error")), "info")
            return
        }
        if (!visible || closing) {
            open()
            closing = false
        }
        column.Accessible.announce(column.Accessible.name)
    }
    function release() {
        if (Ui.pipMode || Ui.covered || !held || folded) return
        held = false
        open()
    }
    // a theme that shows something torn mends it first
    property bool mending: false
    property string retries: ""
    Connections {
        target: MainWindow
        // one said on the player's page takes the retry over as well
        function onErrorReported(message, header, action) {
            if (action) notifier.retries = header + "\n" + (message || qsTr("An error has occurred."))
        }
    }
    function tryAgain() {
        if (frame.mends > 0 && !mending && !Theme.reduceMotion) {
            mending = true
            return
        }
        close()
        App.playlist.retry()
    }
    Timer { interval: notifier.frame.mends; running: notifier.mending; onTriggered: notifier.tryAgain() }

    Connections {
        target: Ui
        function onPipModeChanged() { notifier.release() }
        function onPageChanged() { if (notifier.folds && notifier.opened) fold.restart() }
        function onCoveredChanged() {
            if (Ui.covered && notifier.visible) {
                notifier.held = true
                notifier.close()
            }
            notifier.release()
        }
    }

    readonly property SlipFrame frame: (ground as Skinned)?.skin?.frame ?? unread
    SlipFrame { id: unread; width: 452 }
    // where the pages begin beside the side bar, for a theme that takes the whole page
    property real pageLeft: 0
    readonly property bool whole: frame.place === "page"
    readonly property bool small: frame.small
    // how far it has taken the place of the page
    readonly property real instead: whole && visible ? opacity : 0
    // the page stays in use while one that folds itself up is there
    modal: !folds
    closePolicy: folds ? Popup.CloseOnEscape : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    dim: frame.veil
    slam: frame.slam
    told: (ground as Skinned)?.skin?.told ?? 1
    readonly property Translate shift: Translate { x: -Ui.sp(14) * (1 - notifier.told); y: (ground as Skinned)?.skin?.sink ?? 0 }
    focus: !folds
    dialog: true
    parent: Overlay.overlay
    readonly property point rest: !parent ? Qt.point(0, 0) : whole ? Qt.point(pageLeft, Ui.barHeight)
                                  : frame.place === "corner" ? Qt.point(Math.round(parent.width - width - Ui.sp(26)), Math.round(parent.height - height - Ui.sp(24) - lift))
                                  : Qt.point(Math.round((parent.width - width) / 2), Math.round((parent.height - height) / 2))
    x: rest.x + (home.x - width / 2 - rest.x) * away
    y: rest.y + (home.y - height / 2 - rest.y) * away
    scale: 1 - 0.91 * away
    Binding { target: notifier.background?.parent ?? null; property: "rotation"; value: -40 * notifier.away }
    width: !parent ? Ui.sp(frame.width) : whole ? parent.width - pageLeft : Math.min(Ui.sp(frame.width), parent.width - 60)
    height: whole && parent ? parent.height - Ui.barHeight : implicitHeight
    leftPadding: Ui.sp(frame.left)
    topPadding: Ui.sp(frame.top)
    rightPadding: Ui.sp(frame.right)
    bottomPadding: Ui.sp(frame.bottom)

    background: Skinned {
        id: ground
        readonly property bool wide: notifier.detail !== "" || notifier.said.length > 240
        readonly property real space: notifier.parent ? notifier.parent.height / Ui.sp(1000) * 1000 : 900
        // the page's width, for a theme that takes all of it
        readonly property real across: notifier.parent ? (notifier.parent.width - notifier.pageLeft) / Ui.sp(1000) * 1000 : 1380
        readonly property url cover: notifier.cover
        readonly property bool mending: notifier.mending
        // how high the words and buttons are
        readonly property real taken: column.implicitHeight
        // how wide its buttons are, before scaling
        readonly property real tools: buttons.implicitWidth / Ui.sp(1000) * 1000
        Place.over: Ui.film
        part: "Trouble"
        control: ground
        HoverHandler { id: over }
        Cross { visible: againButton.visible && notifier.frame.cross; z: 1; anchors { top: parent.top; right: parent.right; margins: Ui.sp(6) } }
    }
    component Cross: IconButton {
        iconName: "x"
        tip: qsTr("Close")
        onClicked: notifier.close()
    }

    contentItem: ColumnLayout {
        id: column
        transform: notifier.shift
        Place.slip: notifier.frame.slip
        Place.over: Ui.film
        readonly property Shades pal: Ui.shadesOf(column)
        spacing: Ui.sp(notifier.small ? 5 : 10)
        Accessible.role: Accessible.AlertMessage
        Accessible.name: headerText.text + ". " + notifier.shown.message

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Ui.sp(notifier.small ? 1 : 4)
            Text {
                id: headerText
                Layout.fillWidth: true
                Layout.rightMargin: notifier.frame.cross ? Ui.sp(26) : 0
                text: notifier.shown.header || qsTr("Error")
                textFormat: Text.PlainText
                color: column.pal.text
                font.pixelSize: Ui.tp(notifier.whole ? Theme.titleSize : notifier.small ? Theme.bodySize : Theme.headingSize)
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: notifier.said
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: column.pal.soft
                font.pixelSize: Ui.tp(notifier.whole ? Theme.nameSize : notifier.small ? Theme.captionSize : Theme.bodySize)
            }
        }

        Rectangle {
            visible: notifier.detail !== ""
            Layout.fillWidth: true
            Layout.topMargin: notifier.whole ? Ui.sp(14) : 0
            Layout.bottomMargin: Layout.topMargin
            Layout.preferredHeight: Math.min(Ui.sp(notifier.whole ? 280 : 196), detailText.implicitHeight + Ui.sp(20))
            color: notifier.whole ? "transparent" : column.pal.tint
            border { width: notifier.whole ? 0 : 1; color: column.pal.line }
            Loader { anchors.fill: parent; active: notifier.whole; sourceComponent: Card { kind: "log" } }
            Flickable {
                id: detailScroll
                anchors { fill: parent; margins: Ui.sp(10); rightMargin: Ui.sp(4) }
                contentWidth: width
                contentHeight: detailText.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: AppScrollBar {}
                Text {
                    id: detailText
                    width: detailScroll.width - Ui.sp(Theme.scrollbarGutter)
                    text: notifier.detail
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: column.pal.text
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
            }
        }

        RowLayout {
            id: buttons
            Layout.fillWidth: true
            Layout.topMargin: notifier.small ? 0 : Ui.sp(2)
            spacing: Ui.sp(notifier.frame.apart)

            AppButton {
                id: againButton
                visible: notifier.shown.action !== "" && notifier.shown.header + "\n" + notifier.shown.message === notifier.retries
                compact: notifier.small
                iconName: "refresh-cw"
                text: qsTr("Try again")
                onClicked: notifier.tryAgain()
            }
            AppButton {
                compact: notifier.small
                iconName: "copy"
                text: qsTr("Copy")
                secondary: true
                onClicked: App.copyToClipboard(headerText.text + "\n" + notifier.shown.message)
            }
            AppButton {
                compact: notifier.small
                iconName: "scroll-text"
                text: qsTr("View logs")
                secondary: true
                onClicked: { notifier.close(); notifier.logsRequested() }
            }
            AppButton {
                visible: notifier.whole && againButton.visible
                iconName: "x"
                text: qsTr("Close")
                secondary: true
                onClicked: notifier.close()
            }
            Item { Layout.fillWidth: true }
            RowLayout {
                visible: notifier.errors.length > 1
                spacing: 0
                IconButton {
                    iconName: "chevron-left"
                    tip: qsTr("Previous")
                    enabled: notifier.current > 0
                    onClicked: notifier.current -= 1
                }
                Text {
                    text: qsTr("%1 of %2").arg(notifier.current + 1).arg(notifier.errors.length)
                    color: column.pal.sub
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
                IconButton {
                    iconName: "chevron-right"
                    tip: qsTr("Next")
                    enabled: notifier.current < notifier.errors.length - 1
                    onClicked: notifier.current += 1
                }
            }
            AppButton {
                id: okButton
                visible: !againButton.visible
                compact: notifier.small
                text: qsTr("OK")
                onClicked: notifier.close()
            }
            Cross { visible: againButton.visible && !notifier.whole && !notifier.frame.cross }
        }
        Item { visible: notifier.whole; Layout.fillHeight: true }
    }

    onOpened: if (!folds) (againButton.visible ? againButton : okButton).forceActiveFocus(Qt.TabFocusReason)
    onClosed: {
        mending = false
        if (!held) {
            errors = []
            current = 0
        }
        MainWindow.notificationClosed()
    }
}

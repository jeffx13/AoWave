pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: tile

    // shot, line, box or issue
    property string form: "shot"
    property string title: ""
    // meta gives way to a name that needs room, must does not
    property string meta: ""
    property string must: ""
    readonly property string told: [meta, must].filter(part => part).join(" · ")
    property string tag: ""
    property string icon: "play"
    // an issue's part and its release day in two lines; fresh marks one out in the last days
    property string part: ""
    property string weekday: ""
    property string day: ""
    property bool fresh: false
    // an extra, which stands apart from the issues
    property bool aside: false
    property url still
    property bool seen: false
    // the one to go on with
    property bool now: false
    // not to be played yet
    property bool early: false
    // how much is played of one that is begun, else -1
    property real progress: -1
    // 0 not here, 1 on its way, 2 on this PC
    property int onDisk: 0
    // one on its way: {state, progress}, as App.downloadsUnderWay tells
    property var load: null
    readonly property string sign: load ? ["waiting", "running", "paused", "failed"][load.state] : onDisk === 1 ? "waiting"
                                   : onDisk === 2 ? "here" : picked ? "picked" : ""
    readonly property string diskIcon: ({ failed: "circle-alert", paused: "pause", waiting: "clock", here: "download-done" })[sign] ?? "download"
    property bool picking: false
    property bool picked: false
    property bool preview: false
    property bool keyed: false
    property string downloadTip: qsTr("Download")
    // a picture alone takes the click, not the name under it
    readonly property bool hovered: hover.hovered && (!shot || hover.point.position.y <= shotHeight)
    // 0 to 1 as the watched mark comes down, which waits while the page is out of sight
    property real stamp: 1
    property bool made: false
    Component.onCompleted: made = true
    onSeenChanged: {
        stamping.stop()
        stamp = made && seen ? 0 : 1
        if (stamp === 0 && visible) stampAfter(0)
    }
    onVisibleChanged: if (visible && stamp === 0) stampAfter(Theme.look.turn)
    function stampAfter(ms) { until.duration = Theme.dur(ms); stamping.restart() }
    SequentialAnimation {
        id: stamping
        PauseAnimation { id: until }
        NumberAnimation { target: tile; property: "stamp"; to: 1; duration: Theme.dur(Theme.look.stamp) }
    }

    signal played(bool queued)
    signal menuAsked()
    signal seenToggled()
    signal downloadAsked()

    readonly property bool shot: form === "shot"
    readonly property int lines: Theme.look.details.lines
    readonly property real shotHeight: Math.round(width * 9 / 16)
    readonly property string seenTip: Ui.tipWithKey(seen ? qsTr("Mark unwatched") : qsTr("Mark watched"), "toggleWatched")

    HoverHandler { id: hover }
    MouseArea {
        width: parent.width
        height: tile.shot ? tile.shotHeight : parent.height
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => mouse.button === Qt.RightButton ? tile.menuAsked() : tile.played(mouse.button === Qt.MiddleButton)
    }
    Loader {
        anchors.fill: parent
        sourceComponent: tile.shot ? shotForm : tile.form === "line" ? lineForm : tile.form === "issue" ? issueForm : boxForm
    }

    component Title: Text {
        id: named
        property string more: ""
        property var words: null
        text: tile.title
        elide: Text.ElideRight
        color: words ? words : tile.now && !Theme.look.details.calm ? Theme.textAccent : tile.seen ? Theme.textMuted : Theme.textPrimary
        font.pixelSize: Ui.tp(Theme.bodySize)
        Loader {
            active: hover.hovered && (named.truncated || named.more !== "")
            sourceComponent: AppToolTip { parent: named; text: [named.text, named.more].filter(part => part).join(" · "); visible: true }
        }
    }

    Component {
        id: shotForm
        Item {
            id: whole
            readonly property real above: Ui.sp(Theme.look.details.shotAbove)
            property real up: tile.hovered ? 1 : 0
            Behavior on up { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
            rotation: (back.skin?.tilt ?? 0) * (1 - up)
            scale: 1 + (back.skin?.grow ?? 0) * up
            transform: Translate { y: (back.skin?.sink ?? 0) - Ui.sp(Math.max(0, back.skin?.rise ?? 0)) * whole.up }
            Item {
                id: frame
                width: parent.width
                height: tile.shotHeight
                Skinned { id: back; anchors.fill: parent; part: "ShotBack"; control: tile }
                Loader {
                    anchors.fill: shot
                    active: !!back.skin?.cut
                    opacity: shot.opacity
                    sourceComponent: CutImage { source: shot; way: back.skin.cut; grey: tile.seen && tile.stamp >= 0.32 ? 1 : 0; under: tile.hovered; at: hover.point.position }
                }
                Picture {
                    id: shot
                    visible: !back.skin?.cut && !back.skin?.draws
                    anchors {
                        fill: parent
                        margins: back.skin?.inset ?? 0
                        bottomMargin: (back.skin?.inset ?? 0) + (back.skin?.foot ?? 0)
                    }
                    source: tile.still
                    sourceSize.width: Math.ceil(Ui.sp(260) * 1.5)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                }
                Skinned { anchors.fill: parent; part: "ShotFront"; control: tile }
                FocusRing { shown: tile.keyed }
            }
            Loader {
                anchors { right: frame.right; bottom: frame.bottom; margins: Ui.sp(8) }
                active: tile.hovered || tile.keyed
                sourceComponent: Row {
                    spacing: Ui.sp(6)
                    IconButton {
                        size: "large"
                        implicitWidth: Ui.sp(34)
                        variant: "accent"
                        focusPolicy: Qt.NoFocus
                        iconName: "play"
                        tip: qsTr("Play")
                        onClicked: tile.played(false)
                    }
                    IconButton {
                        size: "large"
                        implicitWidth: Ui.sp(34)
                        onPicture: true
                        focusPolicy: Qt.NoFocus
                        iconName: tile.diskIcon
                        active: tile.onDisk > 0
                        tip: tile.downloadTip
                        onClicked: tile.downloadAsked()
                    }
                    IconButton {
                        visible: !tile.preview
                        size: "large"
                        implicitWidth: Ui.sp(34)
                        onPicture: true
                        focusPolicy: Qt.NoFocus
                        iconName: tile.seen ? "eye-off" : "eye"
                        tip: tile.seenTip
                        onClicked: tile.seenToggled()
                    }
                }
            }
            Title {
                id: name
                anchors { left: parent.left; right: said.visible ? said.left : parent.right; top: frame.bottom }
                anchors { leftMargin: back.skin?.brim ?? 0; rightMargin: said.visible ? Ui.sp(10) : (back.skin?.brim ?? 0) + (back.skin?.tail ?? 0); topMargin: whole.above }
                more: said.text === tile.told ? "" : tile.told
                wrapMode: tile.lines > 1 ? Text.Wrap : Text.NoWrap
                maximumLineCount: tile.lines
            }
            Meta {
                id: said
                // a name of two lines keeps most of the width
                text: name.implicitWidth + all.advanceWidth + Ui.sp(10) + 2 * (back.skin?.brim ?? 0) + (back.skin?.tail ?? 0) <= parent.width
                      || tile.lines > 1 && all.advanceWidth <= parent.width * 0.42 ? tile.told : tile.must
                TextMetrics { id: all; font: said.font; text: tile.told }
                anchors { right: parent.right; rightMargin: (back.skin?.brim ?? 0) + (back.skin?.tail ?? 0); top: frame.bottom; topMargin: whole.above + Ui.sp(1) }
            }
        }
    }

    Component {
        id: lineForm
        Item {
            Skinned { id: back; anchors.fill: parent; part: "EpisodeLine"; control: tile }
            Number {
                id: number
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(Ui.sp(28), implicitWidth) + 2 * (back.skin?.inset ?? 0)
                size: Theme.bodySize
                ink: back.skin?.ink ?? Theme.textAccent
            }
            Title {
                id: name
                anchors { left: number.right; leftMargin: Ui.sp(12); right: tail.left; rightMargin: Ui.sp(10); verticalCenter: parent.verticalCenter }
                words: back.skin?.wordInk ?? null
            }
            // a click on a button takes no focus, as the list has keys of its own
            Row {
                id: tail
                anchors { right: parent.right; rightMargin: Ui.sp(4); verticalCenter: parent.verticalCenter }
                spacing: Ui.sp(6)
                Meta { anchors.verticalCenter: parent.verticalCenter; rightPadding: Ui.sp(2); words: back.skin?.wordInk ?? null }
                // the theme's mark of a watched one is the button that takes it back
                Item {
                    visible: !tile.preview || tile.seen
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: mark.implicitWidth
                    implicitHeight: mark.implicitHeight
                    IconButton {
                        id: mark
                        visible: !tile.preview
                        size: "small"
                        iconSize: Ui.sp(16)
                        focusPolicy: Qt.NoFocus
                        iconName: tile.seen ? "" : "eye"
                        tint: back.skin?.wordInk ?? "transparent"
                        tip: tile.seenTip
                        onClicked: tile.seenToggled()
                    }
                    Loader {
                        anchors.centerIn: parent
                        active: tile.seen
                        width: Ui.sp(24)
                        height: width
                        sourceComponent: Skinned { part: "Seen"; control: tile }
                    }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "small"
                    iconSize: Ui.sp(16)
                    focusPolicy: Qt.NoFocus
                    iconName: tile.diskIcon
                    tint: back.skin?.wordInk ?? (tile.sign === "failed" ? Theme.danger : tile.onDisk === 2 ? Theme.success : tile.onDisk === 1 ? Theme.textAccent : "transparent")
                    tip: tile.downloadTip
                    onClicked: tile.downloadAsked()
                }
            }
            Played { x: name.x; width: parent.width - x; height: Ui.sp(3); anchors { bottom: parent.bottom; bottomMargin: Ui.sp(2) } }
            FocusRing { shown: tile.keyed; outset: 0 }
        }
    }

    Component {
        id: boxForm
        Item {
            Skinned { id: back; anchors.fill: parent; part: "EpisodeBox"; control: tile }
            Number {
                readonly property bool nook: back.skin?.nook ?? false
                anchors { centerIn: nook ? undefined : parent; left: nook ? parent.left : undefined; top: nook ? parent.top : undefined; leftMargin: Ui.sp(8); topMargin: Ui.sp(4) }
                width: Math.min(implicitWidth, parent.width - Ui.sp(8))
                size: back.skin?.figure ?? 17
                ink: back.skin?.ink ?? Theme.textPrimary
            }
            Marks { drawn: back.skin?.draws ?? false; ink: back.skin?.ink ?? Theme.textPrimary }
        }
    }

    Component {
        id: issueForm
        Item {
            id: issue
            Skinned { id: back; anchors.fill: parent; part: "EpisodeBox"; control: tile }
            readonly property color ink: back.skin?.ink ?? Theme.textPrimary
            Column {
                anchors { left: parent.left; right: parent.right; leftMargin: Ui.sp(12); rightMargin: Ui.sp(12); verticalCenter: parent.verticalCenter }
                Row {
                    id: heading
                    width: parent.width
                    spacing: Ui.sp(6)
                    readonly property real room: width - (tile.seen ? Ui.sp(14) : 0) - (half.visible ? half.width + spacing : 0)
                    Text {
                        id: head
                        width: Math.min(implicitWidth, parent.room)
                        text: tile.tag !== "" ? tile.tag : tile.title
                        color: issue.ink
                        font.pixelSize: Ui.tp(tile.tag !== "" ? 19 : Theme.bodySize)
                        // a number is never cut short
                        fontSizeMode: tile.tag !== "" ? Text.HorizontalFit : Text.FixedSize
                        minimumPixelSize: Ui.tp(Theme.captionSize)
                        elide: Text.ElideRight
                    }
                    Text {
                        id: half
                        visible: text !== ""
                        anchors.baseline: head.baseline
                        text: tile.part
                        color: issue.ink
                        font.pixelSize: Ui.tp(Theme.bodySize)
                    }
                }
                Item {
                    visible: weekday.text !== "" || tile.fresh && !tile.seen
                    width: parent.width
                    height: weekday.implicitHeight
                    Text {
                        id: weekday
                        width: parent.width - (word.visible ? word.width + Ui.sp(6) : 0)
                        text: tile.early ? tile.must : tile.weekday
                        color: Qt.alpha(issue.ink, 0.85)
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        elide: Text.ElideRight
                    }
                    Text {
                        id: word
                        readonly property bool fits: heading.room - head.implicitWidth > width + 2 * heading.spacing
                        visible: tile.fresh && !tile.seen
                        anchors.right: parent.right
                        y: fits ? head.baselineOffset - baselineOffset - parent.y : 0
                        text: qsTr("New")
                        color: tile.now || tile.picked ? issue.ink : Theme.textAccent
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                }
                Text {
                    width: parent.width
                    visible: text !== ""
                    text: tile.day !== "" ? tile.day : tile.tag !== "" && tile.title !== tile.tag ? tile.title : ""
                    color: Qt.alpha(issue.ink, 0.85)
                    font.pixelSize: Ui.tp(Theme.captionSize)
                    elide: Text.ElideRight
                }
            }
            Marks { drawn: back.skin?.draws ?? false; ink: back.skin?.ink ?? Theme.textPrimary }
        }
    }

    // what a box and an issue carry over their words
    component Marks: Item {
        id: marks
        // the theme draws the progress itself
        property bool drawn: false
        property color ink
        anchors.fill: parent
        Loader {
            anchors.fill: parent
            active: tile.aside && tile.sign === ""
            sourceComponent: Dashes { pencil: Qt.alpha(marks.ink, 0.7) }
        }
        Loader {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Ui.sp(6); bottomMargin: Ui.sp(4) }
            height: Ui.sp(3)
            active: !marks.drawn && (tile.progress >= 0 || tile.sign === "running")
            sourceComponent: ProgressLine { progress: tile.sign === "running" ? tile.load.progress : tile.progress; onPicture: tile.now }
        }
        Loader {
            anchors { right: parent.right; bottom: parent.bottom; margins: -Ui.sp(7) }
            width: Ui.sp(20)
            height: width
            active: tile.sign !== ""
            sourceComponent: Skinned { part: "Sign"; control: tile }
        }
        FocusRing { shown: tile.keyed }
        Loader {
            active: tile.hovered && tile.title !== ""
            sourceComponent: AppToolTip { parent: tile; text: [tile.title, tile.told].filter(part => part).join(" · "); visible: true }
        }
    }
    component Meta: Text {
        property var words: null
        visible: text !== ""
        text: tile.told
        color: words ? words : tile.early ? Theme.textWarning : Theme.textMuted
        font.pixelSize: Ui.tp(Theme.captionSize)
    }
    component Number: Text {
        id: number
        property int size: 17
        property color ink: Theme.textPrimary
        horizontalAlignment: Text.AlignHCenter
        text: tile.tag
        color: ink
        font.pixelSize: Ui.tp(size)
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Ui.tp(Theme.captionSize)
        Loader {
            anchors.centerIn: parent
            active: tile.tag === ""
            sourceComponent: AppIcon { name: tile.icon; size: Ui.sp(16); color: number.ink }
        }
    }
    component Played: Loader {
        active: tile.progress >= 0
        sourceComponent: ProgressLine { progress: tile.progress }
    }
}

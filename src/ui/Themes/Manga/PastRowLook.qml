pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property Item control
    readonly property var show: control
    readonly property int count: show.beside
    readonly property int column: show.column
    // the widths of a line's panels, in hundredths, another way each day
    readonly property var widths: [[[100], [100]], [[52, 48], [47, 53]], [[32, 36, 32], [36, 30, 34]], [[26, 23, 27, 24], [24, 27, 22, 27]]][Math.min(4, count) - 1][
        (Math.round(Date.parse(show.day) / 86400000) + show.line) % 2]
    readonly property bool begun: show.watchState === "resume"
    readonly property real base: Ui.sp(69)
    readonly property real lap: Ui.sp(14)
    room: panel

    MangaPanel {
        Place.pointer: Qt.PointingHandCursor
        id: panel
        // its paper is light by night too
        Place.slip: true
        readonly property real unit_: (look.width - look.base + (look.count - 1) * look.lap) / 100
        x: look.base + look.widths.slice(0, look.column).reduce((all, one) => all + one, 0) * unit_ - look.column * look.lap
        transform: Translate { id: slid }
        SequentialAnimation {
            id: slide
            PauseAnimation { duration: Math.max(0, 30 + (look.show.line * look.count + look.column) * 28) }
            NumberAnimation { target: slid; property: "x"; to: 0; duration: Theme.dur(180); easing { type: Easing.OutBack; overshoot: 0.8 } }
        }
        Component.onCompleted: if (Theme.alive && !Theme.reduceMotion && Ui.scrolled === 0) { slid.x = look.width; Qt.callLater(slide.start) }
        unit: unit_
        grow: look.widths[look.column] ?? 100
        height: parent.height
        left_: look.column > 0 ? Ui.sp(18) : 0
        right_: look.column < look.count - 1 ? Ui.sp(18) : 0
        progress: look.begun ? look.show.episodeProgress : 0
        posterWide: 0.27
        poster.source: look.show.cover
        MouseArea {
            anchors.fill: parent
            containmentMask: panel.containmentMask
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => look.show.take(mouse)
        }

        MangaCut {
            visible: look.show.selected || look.show.keyed
            anchors.fill: parent
            fill: "transparent"
            rim: Ui.sp(5)
            edge: look.show.selected ? "#ffe200" : look.pal.accent
            a: Qt.point(panel.left_, 0)
            c: Qt.point(width - panel.right_, height)
        }
        Text {
            id: time
            x: panel.wordsX
            y: Ui.sp(9)
            visible: !look.show.selecting && look.show.playedAt > 0
            text: Ui.clockText(new Date(look.show.playedAt * 1000))
            color: "#463d3f"
            font.pixelSize: Ui.tp(15)
            HoverHandler { id: over }
            Loader {
                active: over.hovered
                sourceComponent: AppToolTip { parent: time; text: qsTr("Played %1").arg(new Date(look.show.playedAt * 1000).toLocaleString(Qt.locale(), Locale.LongFormat)); visible: true }
            }
        }
        Rectangle {
            visible: look.show.selecting
            x: panel.wordsX
            y: Ui.sp(8)
            width: Ui.sp(34)
            height: width
            color: "#1b1718"
            Rectangle { anchors { fill: parent; margins: 3 } color: look.show.selected ? "#c4000f" : "#fffdf8" }
            AppIcon { visible: look.show.selected; anchors.centerIn: parent; name: "check"; size: Ui.sp(22); color: "#ffffff" }
        }
        Row {
            x: panel.rightAt(Ui.sp(8)) - width - Ui.sp(8)
            y: Ui.sp(9)
            spacing: Ui.sp(4)
            Repeater {
                model: 2
                delegate: IconButton {
                    id: tool
                    required property int index
                    readonly property bool more: index === 0
                    focusPolicy: Qt.NoFocus
                    implicitWidth: Ui.sp(27)
                    iconSize: Ui.sp(17)
                    destructive: !more
                    iconName: more ? "ellipsis" : "trash-2"
                    tip: more ? qsTr("More actions") : qsTr("Remove from History")
                    accessibleName: (more ? qsTr("More actions for %1") : qsTr("Remove %1 from History")).arg(look.show.title)
                    onClicked: more ? look.show.openMenu(tool) : look.show.remove()
                }
            }
        }
        Column {
            x: panel.wordsX
            y: Ui.sp(31)
            width: panel.wordsWide
            spacing: Ui.sp(2)
            Row {
                width: parent.width
                spacing: Ui.sp(5)
                AppIcon {
                    id: list
                    visible: look.show.libraryType >= 0
                    anchors.verticalCenter: titled.verticalCenter
                    name: visible ? Ui.libraryTypeIcons[look.show.libraryType] ?? "library" : ""
                    size: Ui.sp(15)
                    color: "#1b1718"
                }
                Text {
                    id: titled
                    width: parent.width - (list.visible ? list.width + parent.spacing : 0)
                    text: look.show.title
                    color: "#1b1718"
                    font.pixelSize: Ui.tp(17)
                    elide: Text.ElideRight
                    opacity: Ui.siteGone(look.show) ? 0.75 : 1
                    readonly property string more: [truncated ? text : "", look.show.libraryType >= 0 ? Ui.libraryTypeNames[look.show.libraryType] ?? "" : ""].filter(part => part !== "").join(" · ")
                    HoverHandler { id: overName }
                    Loader { active: overName.hovered && titled.more !== ""; sourceComponent: AppToolTip { parent: titled; text: titled.more; visible: true } }
                }
            }
            Text {
                id: said
                width: parent.width
                readonly property string stands: Ui.stateLine(look.show)
                readonly property string whole: [Ui.episodeLine(look.show), stands].filter(part => part !== "").join(" · ")
                text: whole
                color: Ui.siteGone(look.show) ? "#a31a08" : "#463d3f"
                font.pixelSize: Ui.tp(15)
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                HoverHandler { id: overSaid }
                Loader { active: overSaid.hovered && said.truncated; sourceComponent: AppToolTip { parent: said; text: said.whole; visible: true } }
            }
        }
        AppButton {
            visible: look.show.playLabel !== ""
            focusPolicy: Qt.NoFocus
            x: panel.wordsX
            y: parent.height - panel.barHigh - Ui.sp(10) - height
            compact: panel.wordsWide < implicitContentWidth + Ui.sp(40)
            implicitHeight: Ui.sp(32)
            width: Math.min(implicitWidth, panel.wordsWide)
            secondary: !(look.begun && look.show.first)
            iconName: look.show.watchState === "next" ? "skip-forward" : "play"
            text: look.show.playLabel
            onClicked: look.show.play()
        }
    }
}

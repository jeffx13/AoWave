pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    tall: Ui.sp(318)
    objectName: "mangaAlbum"

    property int issues: App.keepsakes.issues()
    property int read: Number(App.settings.value("manga/read", 0))
    onVisibleChanged: if (visible) count()
    function count() {
        issues = App.keepsakes.issues()
        read = Number(App.settings.value("manga/read", 0))
    }
    // every issue's week is counted back from the newest one's
    readonly property var newest: issues > 0 ? App.keepsakes.issue(issues) : ({})
    function monday(n) {
        const from = new Date(newest.from + "T00:00:00")
        return new Date(from.getFullYear(), from.getMonth(), from.getDate() - 7 * (issues - n))
    }

    readonly property real wide: Ui.sp(44)
    readonly property real step: wide + Ui.sp(2)
    readonly property real head: Ui.sp(34)
    readonly property real art: Ui.sp(178)
    readonly property real high: head + art + Ui.sp(28)
    // the scroll's files are 400 high, 2400 long each and 16188 long together
    readonly property real scale_: art / 400
    readonly property real length: 16188 * scale_
    readonly property real piece: 2400 * scale_

    component Slice: Item {
        id: slice
        property real from: 0
        readonly property real at: from % look.length
        readonly property int first: Math.floor(at / look.piece)
        clip: true
        Repeater {
            // one more, since the last of the seven is shorter
            model: Math.max(0, Math.ceil((slice.width + slice.at - slice.first * look.piece) / look.piece) + 1)
            Picture {
                required property int index
                // the scroll begins again at its end
                readonly property int which: (slice.first + index) % 7
                x: Math.floor((slice.first + index) / 7) * look.length + which * look.piece - slice.at
                width: (which === 6 ? 16188 - 6 * 2400 : 2400) * look.scale_
                height: slice.height
                source: x < slice.width ? "qrc:/App/resources/themes/manga/scroll" + which + ".webp" : ""
                asynchronous: true
                mipmap: true
            }
        }
    }

    Row {
        id: title
        spacing: Ui.sp(14)
        height: Ui.sp(34)
        MangaLabel { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Back issues"); size: 20; pad: 12; rotation: -1.3 }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: look.issues === 0 ? qsTr("The first issue comes out next Monday") : look.issues === 1 ? qsTr("1 issue") : qsTr("%1 issues").arg(look.issues)
            color: look.pal.sub
            font.pixelSize: Ui.tp(Theme.captionSize)
        }
    }
    Row {
        anchors.right: parent.right
        height: title.height
        spacing: Ui.sp(6)
        visible: shelf.contentWidth > shelf.width + 1
        IconButton { iconName: "chevron-left"; tip: qsTr("Older issues"); enabled: !shelf.atXBeginning; onClicked: shelf.page(-1) }
        IconButton { iconName: "chevron-right"; tip: qsTr("Newer issues"); enabled: !shelf.atXEnd; onClicked: shelf.page(1) }
    }

    Item {
        id: bay
        y: title.height + Ui.sp(22)
        width: parent.width
        height: look.high

        Item {
            id: ghost
            readonly property real begins: Math.max(0, Math.min(look.issues * look.step, bay.width))
            x: begins
            y: look.head
            width: Math.max(0, bay.width - begins)
            height: look.art
            visible: width > 4
            Slice {
                from: look.issues * look.wide
                width: parent.width
                height: parent.height
                opacity: Theme.night ? 0.3 : 0.4
                layer.enabled: true
                layer.effect: ShaderEffect {
                    readonly property color ink: Theme.night ? "#7fc4e8" : "#3f9fd6"
                    fragmentShader: "qrc:/App/src/ui/shaders/manga_ghost.frag.qsb"
                }
            }
        }
        Item {
            visible: ghost.width >= look.wide
            x: look.issues * look.step
            width: look.wide
            height: look.high
            Repeater {
                model: Math.floor(look.high / Ui.sp(9))
                Item {
                    required property int index
                    y: index * Ui.sp(9)
                    Rectangle { width: 2; height: Ui.sp(5); color: look.pal.key }
                    Rectangle { x: look.wide - 2; width: 2; height: Ui.sp(5); color: look.pal.key }
                }
            }
            Text {
                anchors.centerIn: parent
                rotation: 90
                text: qsTr("Next Monday")
                color: look.pal.key
                font.pixelSize: Ui.tp(15)
            }
        }

        ListView {
            id: shelf
            width: parent.width
            height: parent.height
            orientation: ListView.Horizontal
            spacing: look.step - look.wide
            boundsBehavior: Flickable.StopAtBounds
            model: look.issues
            activeFocusOnTab: count > 0
            keyNavigationEnabled: true
            highlightMoveDuration: Theme.dur(150)
            Accessible.role: Accessible.List
            Accessible.name: qsTr("Back issues")
            onCountChanged: Qt.callLater(latest)
            onWidthChanged: Qt.callLater(latest)
            function latest() {
                currentIndex = count - 1
                positionViewAtEnd()
            }
            function page(way) {
                scrolling.to = Math.max(originX, Math.min(originX + contentWidth - width, contentX + way * (width - look.step)))
                scrolling.restart()
            }
            NumberAnimation { id: scrolling; target: shelf; property: "contentX"; duration: Theme.dur(240); easing.type: Easing.OutCubic }
            Keys.onReturnPressed: reader.open(currentIndex + 1)
            Keys.onEnterPressed: reader.open(currentIndex + 1)
            Keys.onSpacePressed: reader.open(currentIndex + 1)

            delegate: Item {
                id: spine
                required property int index
                readonly property int number: index + 1
                readonly property date out: { const from = look.monday(number); return new Date(from.getFullYear(), from.getMonth(), from.getDate() + 7) }
                readonly property color band: ["#ffe200", "#e60012", "#00a0e9", "#e5007f"][out.getMonth() % 4] ?? "#ffe200"
                readonly property color onBand: out.getMonth() % 4 === 1 || out.getMonth() % 4 === 3 ? "#ffffff" : "#1b1718"
                readonly property bool pulled: hand.containsMouse || shelf.activeFocus && ListView.isCurrentItem
                width: look.wide
                height: look.high
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("No. %1").arg(number)
                Accessible.onPressAction: reader.open(number)

                Item {
                    id: book
                    width: parent.width
                    height: parent.height
                    y: spine.pulled ? -Ui.sp(14) : 0
                    Behavior on y { NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }
                    Rectangle { anchors.fill: parent; color: "#f4eee0" }
                    Slice {
                        y: look.head
                        width: parent.width
                        height: look.art
                        from: spine.index * look.wide
                    }
                    Rectangle {
                        width: parent.width
                        height: look.head
                        color: spine.band
                        Text { anchors.centerIn: parent; text: spine.number; color: spine.onBand; font.pixelSize: Ui.tp(spine.number > 99 ? 15 : 19) }
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 2; color: "#1b1718" }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: parent.height - look.head - look.art
                        color: "#1b1718"
                        Text { anchors.centerIn: parent; text: spine.out.getDate() + "/" + (spine.out.getMonth() + 1); color: "#fffdf8"; font.pixelSize: Ui.tp(15) }
                    }
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "#50000000" }
                            GradientStop { position: 0.16; color: "#00000000" }
                            GradientStop { position: 0.86; color: "#00000000" }
                            GradientStop { position: 1; color: "#3a000000" }
                        }
                    }
                    Rectangle { anchors.fill: parent; color: "transparent"; border { width: spine.pulled ? 3 : 1; color: spine.pulled && shelf.activeFocus ? "#e60012" : "#1b1718" } }
                    Rectangle {
                        visible: spine.number === look.issues && look.read < spine.number
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.top; bottomMargin: -Ui.sp(3) }
                        width: fresh.implicitWidth + Ui.sp(8)
                        height: Ui.sp(18)
                        rotation: -8
                        color: "#e60012"
                        Text { id: fresh; anchors.centerIn: parent; text: qsTr("New"); color: "#ffffff"; font.pixelSize: Ui.tp(15) }
                    }
                }
                MouseArea {
                    id: hand
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        shelf.currentIndex = spine.index
                        reader.open(spine.number)
                    }
                }
                Loader {
                    active: spine.pulled
                    sourceComponent: AppToolTip {
                        parent: book
                        visible: true
                        readonly property var week: App.keepsakes.issue(spine.number)
                        text: qsTr("No. %1").arg(spine.number) + " · " + Ui.dateText(look.monday(spine.number), "day") + " – "
                              + Ui.dateText(new Date(week.to + "T00:00:00"), "day") + " · " + Ui.spanText(week.seconds)
                    }
                }
            }
        }
        Rectangle { y: look.high; width: parent.width; height: Ui.sp(8); color: look.pal.key }
        MangaFx { y: look.high + Ui.sp(8); width: parent.width; height: Ui.sp(16); mode: 1; from: Qt.point(0, height); to: Qt.point(0, 0); pitch: 5; ink: look.pal.key; opacity: 0.6 }
    }

    MangaReader {
        id: reader
        onOpenedChanged: if (!opened) look.count()
    }
}

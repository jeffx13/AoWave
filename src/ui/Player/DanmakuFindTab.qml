pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    signal editorReleased()
    readonly property var finder: player.danmakuFinder

    // the list still names the episode before while one opens
    function refresh() {
        if (root.player.isLoading) return
        queryField.offerShowName()
        root.finder.searchIfNew(queryField.text)
    }
    onVisibleChanged: visible ? root.refresh() : root.finder.settle()
    Component.onCompleted: if (visible) root.refresh()
    Connections {
        target: App.playlist
        function onCurrentItemChanged() { if (root.visible) root.refresh() }
    }
    Connections {
        target: root.player
        function onIsLoadingChanged() { if (root.visible) root.refresh() }
    }

    Component {
        id: partHead
        Item {
            id: part
            required property string section
            width: ListView.view.width
            height: Ui.sp(section === "stray" ? 36 : 27)
            Text {
                visible: part.section !== "stray"
                anchors { bottom: parent.bottom; bottomMargin: Ui.sp(5) }
                text: part.section === "on" ? qsTr("On now") : qsTr("Found")
                color: Theme.onOverlayAccent
                font.pixelSize: Ui.tp(Theme.metadataSize)
            }
            Fold { visible: part.section === "stray"; anchors.bottom: parent.bottom }
        }
    }
    // the rows whose length, year or name says they are of another video
    component Fold: AppButton {
        text: qsTr("%1 that don't fit").arg(root.finder.stray)
        iconName: root.finder.unfolded ? "chevron-down" : "chevron-right"
        flat: true
        leftPadding: 0
        Accessible.checkable: true
        Accessible.checked: root.finder.unfolded
        onClicked: root.finder.unfolded = !root.finder.unfolded
    }

    ColumnLayout {
        anchors { fill: parent; bottomMargin: Ui.sp(14) }
        spacing: Ui.sp(8)

        RowLayout {
            Layout.fillWidth: true
            spacing: Ui.sp(8)

            EpisodeField {
                id: queryField
                Layout.fillWidth: true
                issues: true
                placeholderText: qsTr("Search danmaku by title")
                onAccepted: root.finder.search(text)
                onUnfocused: root.editorReleased()
            }
            AppButton {
                text: qsTr("Search")
                iconName: "search"
                wordless: root.width < Ui.sp(420)
                onClicked: root.finder.search(queryField.text)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.finder.inside !== ""
            spacing: Ui.sp(8)
            IconButton { iconName: "chevron-left"; tip: qsTr("Back"); onClicked: root.finder.leave() }
            Text {
                id: said
                Layout.fillWidth: true
                text: root.finder.inside
                elide: Text.ElideRight
                color: Theme.onOverlay
                font.pixelSize: Ui.tp(Theme.bodySize)
                HoverHandler { id: saidHover }
                Loader {
                    active: saidHover.hovered && said.truncated
                    sourceComponent: AppToolTip { parent: said; text: said.text; visible: true }
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            PanelListView {
                id: list
                readonly property int here: root.finder.here
                onHereChanged: if (here >= 0) Qt.callLater(list.positionViewAtIndex, here, ListView.Center)
                anchors.fill: parent
                spacing: Ui.sp(6)
                model: root.finder
                section { property: "part"; delegate: partHead }
                // search status sits below, where it moves nothing as it comes and goes
                footer: Item {
                    id: foot
                    readonly property string news: root.finder.message !== "" ? root.finder.message : root.finder.searching ? qsTr("Searching…") : ""
                    width: list.width
                    height: told.visible ? told.implicitHeight + Ui.sp(24) : 0
                    ColumnLayout {
                        id: told
                        readonly property bool folds: root.finder.inside === "" && root.finder.stray > 0 && !root.finder.unfolded
                        readonly property bool quiet: root.finder.inside === "" && !root.finder.searching && root.finder.silent.length > 0
                        visible: folds || quiet || foot.news !== ""
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: Ui.sp(8)
                        Fold { visible: told.folds }
                        RowLayout {
                            visible: foot.news !== ""
                            spacing: Ui.sp(8)
                            AppSpinner { visible: root.finder.searching; running: visible; radius: Ui.sp(7) }
                            Text {
                                Layout.fillWidth: true
                                text: foot.news
                                wrapMode: Text.Wrap
                                color: Theme.onOverlayDim
                                font.pixelSize: Ui.tp(Theme.metadataSize)
                            }
                        }
                        RowLayout {
                            visible: told.quiet
                            spacing: Ui.sp(8)
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("No answer from %1.").arg(root.finder.silent.join(", "))
                                wrapMode: Text.Wrap
                                color: Theme.onOverlayDim
                                font.pixelSize: Ui.tp(Theme.metadataSize)
                            }
                            AppButton { text: qsTr("Try again"); secondary: true; onClicked: root.finder.retry() }
                        }
                    }
                }
                move: Transition { NumberAnimation { property: "y"; duration: Theme.dur(200); easing.type: Easing.OutCubic } }
                displaced: Transition { NumberAnimation { property: "y"; duration: Theme.dur(200); easing.type: Easing.OutCubic } }
                // what was switched on goes up to the others, though not from under the pointer
                HoverHandler { id: listHover; onHoveredChanged: if (!hovered) root.finder.settle() }
                Connections {
                    target: root.finder
                    function onStrayed() { if (!listHover.hovered) root.finder.settle() }
                }

                delegate: Item {
                    id: found
                    required property int    index
                    required property string site
                    required property string show
                    required property string name
                    required property int    seconds
                    required property bool   on
                    required property int    comments
                    required property bool   loading
                    required property bool   fits
                    required property bool   opens
                    readonly property string detail: [name, seconds > 0 ? Ui.timeText(seconds) : ""].filter(part => part !== "").join(" · ")
                    readonly property bool mayElide: true

                    width: ListView.view.width
                    implicitHeight: words.implicitHeight + Ui.sp(18)
                    Accessible.role: fits ? Accessible.CheckBox : Accessible.Button
                    Accessible.checkable: fits
                    Accessible.checked: on
                    Accessible.name: [site, show, detail].filter(part => part !== "").join(", ")
                    Accessible.onPressAction: root.finder.toggle(found.index)

                    Rectangle {
                        anchors.fill: parent
                        radius: Ui.sp(Theme.look.player.round)
                        color: found.on ? Theme.overlayFillActive : foundHover.hovered ? Qt.alpha(Theme.onOverlay, 0.13) : Theme.overlayFill
                        border { width: 1; color: Qt.alpha(Theme.onOverlay, found.on ? 0.42 : 0.17) }
                        Behavior on color { ColorAnimation { duration: Theme.dur(110) } }
                        Rectangle {
                            visible: found.site !== ""
                            width: Ui.sp(4)
                            height: parent.height
                            color: Ui.danmakuInk(found.site)
                        }
                    }
                    RowLayout {
                        anchors { fill: parent; leftMargin: Ui.sp(16); rightMargin: Ui.sp(12) }
                        spacing: Ui.sp(10)

                        ColumnLayout {
                            id: words
                            spacing: Ui.sp(1)
                            GridLayout {
                                Layout.fillWidth: true
                                columns: list.width < Ui.sp(460) ? 1 : 2
                                columnSpacing: Ui.sp(9)
                                rowSpacing: Ui.sp(1)
                                Text {
                                    Layout.alignment: Qt.AlignTop
                                    visible: text !== ""
                                    text: found.site
                                    color: Ui.danmakuInk(found.site)
                                    font.pixelSize: Ui.tp(Theme.bodySize)
                                }
                                Text {
                                    id: showName
                                    Layout.fillWidth: true
                                    text: found.show
                                    color: Theme.onOverlay
                                    font.pixelSize: Ui.tp(Theme.bodySize)
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }
                            Text {
                                id: episodeName
                                Layout.fillWidth: true
                                visible: text !== ""
                                text: found.detail
                                color: Theme.onOverlayDim
                                font.pixelSize: Ui.tp(Theme.captionSize)
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                        IconButton {
                            visible: found.opens && found.fits
                            iconName: "list-video"
                            tip: qsTr("All episodes")
                            onClicked: root.finder.enter(found.index)
                        }
                        // how many it has; asked for once the row has been in sight for a moment
                        Item {
                            visible: found.fits
                            implicitWidth: Math.max(Ui.sp(46), number.implicitWidth)
                            implicitHeight: Ui.sp(24)
                            AppSpinner {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                visible: found.loading && found.comments < 0
                                running: visible
                                radius: Ui.sp(6)
                            }
                            Text {
                                id: number
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                opacity: found.comments >= 0 || found.comments === -2 ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                                text: found.comments >= 0 ? "%L1".arg(found.comments) : "–"
                                color: found.on ? Theme.onOverlay : Theme.onOverlayDim
                                font.pixelSize: Ui.tp(Theme.bodySize)
                                HoverHandler { id: numberHover }
                                Loader {
                                    active: numberHover.hovered && found.comments === -2
                                    sourceComponent: AppToolTip { parent: number; text: qsTr("Could not load"); visible: true }
                                }
                            }
                            Timer { running: root.visible && found.fits && found.comments === -1 && !found.loading; interval: 400; onTriggered: root.finder.count(found.index) }
                        }
                        AppIcon { visible: !found.fits; name: "chevron-right"; size: Ui.sp(20); color: Theme.onOverlayDim }
                        AppSwitch {
                            visible: found.fits
                            checked: found.on
                            onToggled: {
                                root.finder.toggle(found.index)
                                // one that could not be loaded is not shown as on
                                checked = Qt.binding(() => found.on)
                            }
                        }
                    }
                    HoverHandler { id: foundHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onSingleTapped: root.finder.toggle(found.index) }
                    Loader {
                        active: foundHover.hovered && (showName.truncated || episodeName.truncated)
                        sourceComponent: AppToolTip { parent: found; text: found.show + "\n" + found.detail; visible: true }
                    }
                }
            }
        }
    }
}

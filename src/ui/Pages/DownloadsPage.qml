pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQml.Models
import App

Item {
    id: downloadPage
    Keys.onPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return
        if (Window.activeFocusItem instanceof TextInput) return
        if (event.key === Qt.Key_Slash) {
            urlField.forceActiveFocus()
            event.accepted = true
        } else if ((event.key === Qt.Key_Down || event.key === Qt.Key_Up) && taskList.count > 0) {
            taskList.forceActiveFocus(Qt.TabFocusReason)
            if (taskList.currentIndex < 0) taskList.currentIndex = 0
            event.accepted = true
        }
    }
    onVisibleChanged: if (visible) refresh()
    function refresh() {
        App.downloads.pruneMissing()
        App.downloads.measureSpace()
        // rebuilt so that what was watched since carries its mark
        App.downloads.list.rebuild()
    }
    function mark() { if (visible) App.downloads.list.rebuild() }
    Connections { target: App.library; function onMarksChanged() { Qt.callLater(downloadPage.mark) } }
    Connections { target: App.playlist; function onEpisodeCompleted() { Qt.callLater(downloadPage.mark) } }
    Timer { interval: 30000; repeat: true; running: downloadPage.visible && App.downloads.active > 0; onTriggered: App.downloads.measureSpace() }
    Later {
        id: titleMenu
        anchors.fill: parent
        LabelMenu {}
    }

    function cancelAll(folder = "") {
        const held = App.downloads.holdCancel(-1, folder)
        if (held.length > 0)
            Ui.offerUndo(held.length === 1 ? qsTr("Cancelled 1 download.") : qsTr("Cancelled %1 downloads.").arg(held.length),
                         () => App.downloads.undoCancel(held), () => App.downloads.settleCancel(held))
    }
    function cleanUpWatched() {
        const dialog = cleanupDialog.made()
        dialog.files = App.library.watchedFilesUnder(App.settings.downloadDir, App.playlist.currentFile())
        dialog.open()
    }

    FolderDialog {
        id: folderDialog
        currentFolder: Ui.fileUrl(workDirField.text)
        onAccepted: {
            App.settings.downloadDir = Ui.localPath(selectedFolder)
            workDirField.text = Qt.binding(() => downloadPage.folder)
            workDirField.rejected = false
        }
    }
    HoverHandler {
        cursorShape: Qt.ArrowCursor
    }

    Later {
        id: cleanupDialog
        anchors.fill: parent
        ConfirmDialog {
            id: cleanup
            property var files: []
            readonly property string size: Ui.sizeText(files.reduce((sum, file) => sum + file.size, 0))
            title: qsTr("Clean up watched downloads")
            text: files.length === 0
                  ? qsTr("No watched episodes in the download folder. An episode counts as watched past Settings > While watching > Mark as watched at.")
                  : files.length === 1 ? qsTr("Move 1 watched episode (%1) to the Recycle Bin?").arg(size)
                                       : qsTr("Move %1 watched episodes (%2) to the Recycle Bin?").arg(files.length).arg(size)
            action: files.length > 0 ? qsTr("Move to Recycle Bin") : ""
            actionIcon: "trash-2"
            onConfirmed: {
                App.library.trashFiles(files.map(file => file.path))
                App.downloads.pruneMissing()
            }
        }
    }

    Later {
        id: deleteDialog
        anchors.fill: parent
        ConfirmDialog {
            id: deletion
            property string folder: ""
            property string path: ""
            property string name: ""
            property int files: 0
            property real size: 0
            property int unfinished: 0
            function ask(folder, path, name, files, size, unfinished) {
                deletion.folder = folder
                deletion.path = path
                deletion.name = name
                deletion.files = files
                deletion.size = size
                deletion.unfinished = unfinished
                open()
            }
            title: qsTr("Delete “%1”").arg(name)
            text: {
                if (files === 0)
                    return unfinished === 1 ? qsTr("Delete 1 unfinished download?")
                                            : qsTr("Delete %1 unfinished downloads?").arg(unfinished)
                const bytes = Ui.sizeText(size)
                return (files === 1 ? qsTr("Move 1 episode (%1) to the Recycle Bin?").arg(bytes)
                                    : qsTr("Move %1 episodes (%2) to the Recycle Bin?").arg(files).arg(bytes))
                       + (unfinished === 0 ? "" : " " + (unfinished === 1 ? qsTr("1 unfinished download is deleted too.")
                                                                          : qsTr("%1 unfinished downloads are deleted too.").arg(unfinished)))
            }
            action: files > 0 ? qsTr("Move to Recycle Bin") : qsTr("Delete")
            actionIcon: "trash-2"
            onConfirmed: App.downloads.deleteDownloads(folder, path)
        }
    }

    Later {
        id: detailsDialog
        anchors.fill: parent
        AppPopup {
            id: failure
            property string name: ""
            property string reason: ""
            property string detail: ""
            modal: true
            focus: true
            parent: Overlay.overlay
            anchors.centerIn: Overlay.overlay
            dialog: true
            width: Math.min(Ui.sp(626), parent ? parent.width - 60 : Ui.sp(626))
            padding: 18

            contentItem: ColumnLayout {
                spacing: 12

                Text {
                    Layout.fillWidth: true
                    text: failure.name
                    color: Theme.textPrimary
                    font.pixelSize: Ui.tp(Theme.bodySize)
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: failure.reason
                    color: Theme.textWarning
                    font.pixelSize: Ui.tp(Theme.bodySize)
                    wrapMode: Text.Wrap
                }
                ScrollView {
                    id: detailScroll
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(detailText.implicitHeight + 16, Ui.sp(320))
                    clip: true
                    // a ScrollView leaves a bar of one's own in its corner
                    ScrollBar.vertical: AppScrollBar {
                        parent: detailScroll
                        anchors { top: detailScroll.top; right: detailScroll.right; bottom: detailScroll.bottom }
                    }
                    TextArea {
                        id: detailText
                        text: failure.detail
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.Wrap
                        rightPadding: Ui.sp(Theme.scrollbarGutter)
                        font.pixelSize: Ui.tp(Theme.metadataSize)
                        color: Theme.textSecondary
                        selectionColor: Theme.selection
                        selectedTextColor: color
                        background: Rectangle { radius: 8; color: Theme.surfaceAlt }

                        ContextMenu.menu: null
                        ContextMenu.onRequested: (position) => { detailMenu.active = true; (detailMenu.item as TextMenu).popup(position) }
                        Loader { id: detailMenu; active: false; sourceComponent: TextMenu { target: detailText } }
                    }
                }
                RowLayout {
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    AppButton {
                        secondary: true
                        text: qsTr("Copy")
                        onClicked: App.copyToClipboard(detailText.text)
                    }
                    AppButton {
                        text: qsTr("Close")
                        onClicked: failure.close()
                    }
                }
            }
        }
    }

    property string submitted: ""
    readonly property string folder: Ui.nativePath(App.settings.downloadDir)
    onFolderChanged: App.downloads.measureSpace()
    function download() {
        // without a name, a site's link takes the show's title and any other link its file name
        if (urlField.text === "") {
            urlField.forceActiveFocus()
            return
        }
        if (urlField.text === submitted) return
        if (workDirField.text.trim() !== folder) {
            workDirField.editingFinished()
            if (workDirField.rejected) return
        }
        submitted = urlField.text
        if (!App.downloads.downloadLink(nameField.text, urlField.text, Ui.qualityHeights[qualityBox.currentIndex])) submitted = ""
    }
    Connections {
        target: App.downloads
        function onFinishedChanged() { if (downloadPage.visible) App.downloads.measureSpace() }
        function onLinkAnswered(link, added) {
            if (link !== downloadPage.submitted) return
            if (added && urlField.text === link) {
                nameField.clear()
                urlField.clear()
            }
            downloadPage.submitted = ""
        }
    }

    readonly property Measures.OfDownloads cut: Theme.look.downloads
    // its place is there from the start, so the first download of a day moves nothing
    readonly property real side: width < Ui.sp(980) ? 0 : Ui.sp(cut.side)
    readonly property bool topped: cut.topped
    component Painted: PageTop {
        readonly property real nameEnds: name.x + name.width
        scene: "downloads"
        PageTitle { id: name; text: qsTr("Downloads") }
    }
    Loader {
        id: painted
        anchors { left: parent.left; right: parent.right; rightMargin: downloadPage.cut.short && downloadPage.side > 0 ? downloadPage.side + Ui.sp(downloadPage.cut.gap) : 0 }
        active: downloadPage.topped
        sourceComponent: Painted {}
    }

    Item {
        id: aside
        // 0 to 1, below 0 when nothing was downloaded today
        readonly property real share: App.downloads.today
        readonly property int running: App.downloads.downloading
        readonly property string percent: share < 0 ? "" : Math.floor(share * 100) + "%"
        readonly property string caption: qsTr("of today's downloads")
        visible: downloadPage.side > 0
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: downloadPage.side
        Accessible.role: Accessible.StaticText
        Accessible.name: percent !== "" ? percent + " " + caption : ""
        Skinned { anchors.fill: parent; part: "Today"; control: aside }
    }

    Item {
        id: main
        anchors { fill: parent; leftMargin: Ui.pageMargin; rightMargin: downloadPage.side > 0 ? downloadPage.side + Ui.sp(downloadPage.cut.gap) : Ui.pageMargin }

        ColumnLayout {
            id: head
            y: Ui.sp(downloadPage.topped ? downloadPage.cut.tools : 66)
            width: parent.width
            spacing: Ui.sp(14)

            RowLayout {
                spacing: Ui.sp(8)
                Layout.bottomMargin: Ui.sp(downloadPage.topped ? downloadPage.cut.toolsFoot : 0)
                Text {
                    visible: !downloadPage.topped
                    text: qsTr("Downloads")
                    color: Theme.textPrimary
                    font.pixelSize: Ui.tp(downloadPage.cut.title)
                    Accessible.role: Accessible.Heading
                }
                Item { Layout.fillWidth: true; Layout.minimumWidth: downloadPage.topped ? Math.max(0, ((painted.item as Painted)?.nameEnds ?? 0) - Ui.pageMargin + Ui.sp(6)) : 0 }
                AppTextField {
                    id: workDirField
                    iconName: "folder"
                    text: downloadPage.folder
                    placeholderText: qsTr("Download folder")
                    Layout.fillWidth: true
                    Layout.minimumWidth: Ui.sp(120)
                    Layout.preferredWidth: Ui.sp(420)
                    Layout.maximumWidth: Ui.sp(420)
                    property bool rejected: false
                    // a long path shows from its drive on
                    onActiveFocusChanged: if (!activeFocus) cursorPosition = 0
                    Component.onCompleted: cursorPosition = 0
                    onTextEdited: rejected = false
                    onEditingFinished: {
                        rejected = text.trim() !== "" && !App.settings.commitDownloadDir(text)
                        if (!rejected) text = Qt.binding(() => downloadPage.folder)
                    }
                }
                AppButton {
                    text: qsTr("Choose…")
                    secondary: true
                    onClicked: folderDialog.open()
                }
                IconButton {
                    size: "large"
                    iconName: "folder-open"
                    tip: qsTr("Open folder")
                    onClicked: App.downloads.openFolder(App.settings.downloadDir)
                }
                IconButton {
                    id: optionsButton
                    size: "large"
                    iconName: "settings"
                    tip: qsTr("Download options")
                    active: optionsPopup.up
                    onClicked: optionsPopup.made().toggle()

                    Later {
                        id: optionsPopup
                        anchors.fill: parent
                        AppPopup {
                            id: choicesCard
                            toggledByParent: true
                            focus: true
                            x: optionsButton.width - width
                            y: optionsButton.height + Ui.sp(6) + Ui.hang
                            width: Ui.sp(340)
                            padding: Ui.sp(16)

                            contentItem: ColumnLayout {
                                spacing: 10

                                RowLayout {
                                    spacing: 8
                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("Downloads at once")
                                        color: Theme.textSecondary
                                        font.pixelSize: Ui.tp(Theme.bodySize)
                                        elide: Text.ElideRight
                                    }
                                    AppSpinBox {
                                        from: 1
                                        to: 8
                                        value: App.downloads.maxDownloads
                                        onValueModified: App.downloads.maxDownloads = value
                                        Layout.preferredWidth: Ui.sp(104)
                                        Layout.preferredHeight: Ui.controlHeight
                                    }
                                }

                                RowLayout {
                                    spacing: 8
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text {
                                            Layout.fillWidth: true
                                            text: qsTr("Speed limit")
                                            color: Theme.textSecondary
                                            font.pixelSize: Ui.tp(Theme.bodySize)
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: qsTr("Applies to downloads that start next")
                                            color: Theme.textMuted
                                            font.pixelSize: Ui.tp(Theme.metadataSize)
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                    AppTextField {
                                        id: speedField
                                        property bool rejected: false
                                        placeholderText: qsTr("e.g. 5M")
                                        text: App.settings.maxSpeed
                                        fontSize: Theme.bodySize
                                        Layout.preferredWidth: Ui.sp(104)
                                        Layout.preferredHeight: Ui.controlHeight
                                        onTextEdited: rejected = false
                                        onEditingFinished: {
                                            rejected = !App.settings.commitMaxSpeed(text)
                                            if (!rejected) text = Qt.binding(() => App.settings.maxSpeed)
                                        }
                                    }
                                }
                                Text {
                                    visible: speedField.rejected
                                    Layout.fillWidth: true
                                    text: qsTr("Use a number with K, M or G, like 5M.")
                                    color: Theme.textWarning
                                    font.pixelSize: Ui.tp(Theme.metadataSize)
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
                    }
                }
            }

            Text {
                visible: workDirField.rejected
                Layout.fillWidth: true
                text: qsTr("Could not use that folder. Pick one that exists and can be written to.")
                color: Theme.textWarning
                font.pixelSize: Ui.tp(Theme.bodySize)
                wrapMode: Text.Wrap
            }

            GridLayout {
                readonly property bool narrow: parent.width > 0 && parent.width < urlField.implicitWidth + nameField.implicitWidth + qualityBox.implicitWidth
                                                                     + startButton.implicitWidth + 3 * columnSpacing
                columns: narrow ? 3 : 4
                columnSpacing: Ui.sp(8)
                rowSpacing: Ui.sp(8)
                AppTextField {
                    id: urlField
                    Layout.columnSpan: parent.narrow ? 3 : 1
                    iconName: "link"
                    placeholderText: qsTr("Link to a show, video or m3u8")
                    Layout.fillWidth: true
                    Layout.minimumWidth: Ui.sp(140)
                    onAccepted: downloadPage.download()
                }
                AppTextField {
                    id: nameField
                    placeholderText: qsTr("Filename (optional)")
                    Layout.fillWidth: true
                    Layout.minimumWidth: Ui.sp(90)
                    Layout.preferredWidth: Ui.sp(210)
                    Layout.maximumWidth: Ui.sp(210)
                    onAccepted: urlField.text === "" ? urlField.forceActiveFocus() : downloadPage.download()
                }
                AppComboBox {
                    id: qualityBox
                    // starts at Maximum quality and sets only the downloads started here
                    model: Ui.qualityHeights.map(Ui.qualityName)
                    currentIndex: Math.max(0, Ui.qualityHeights.indexOf(App.settings.maxHeight))
                }
                AppButton {
                    id: startButton
                    iconName: "download"
                    text: qsTr("Download")
                    // off while that link is looked up; another can go in meanwhile
                    enabled: urlField.text !== "" && urlField.text !== downloadPage.submitted
                    onClicked: downloadPage.download()
                }
            }

            RowLayout {
                id: sums
                // its room is kept, so the first download does not push the list down
                readonly property bool some: taskList.count > 0 || App.downloads.list.hiddenCount > 0
                opacity: some ? 1 : 0
                enabled: some
                Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                spacing: Ui.sp(8)
                readonly property int running: App.downloads.downloading
                readonly property int waiting: App.downloads.active - running
                readonly property bool wordless: width < Ui.sp(880)

                Item {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: figuresRow.height
                    Row {
                        id: figuresRow
                        spacing: Ui.sp(16)
                        Sum {
                            visible: App.downloads.active > 0
                            color: Theme.textPrimary
                            longest: qsTr("%1 running").arg(8)
                            text: sums.running > 0 ? qsTr("%1 running").arg(sums.running) : ""
                        }
                        Sum {
                            visible: App.downloads.active > 0 && downloadPage.side === 0 && !sums.wordless
                            longest: qsTr("%1% overall").arg(100)
                            text: sums.running > 0 ? qsTr("%1% overall").arg(Math.floor(App.downloads.today * 100)) : ""
                        }
                        Sum {
                            visible: App.downloads.active > 0
                            longest: Qt.locale().formattedDataSize(1023.9 * 1024, 1, Locale.DataSizeTraditionalFormat) + "/s"
                            text: App.downloads.speed
                        }
                        Sum {
                            visible: App.downloads.active > 0
                            longest: qsTr("%1 left").arg("00:00:00")
                            text: App.downloads.timeLeft
                        }
                        Sum {
                            visible: text !== ""
                            text: App.downloads.failed > 0 ? qsTr("%1 failed").arg(App.downloads.failed) : ""
                        }
                        Sum {
                            visible: text !== ""
                            text: App.downloads.paused > 0 ? qsTr("%1 paused").arg(App.downloads.paused) : ""
                        }
                        Sum {
                            visible: text !== ""
                            text: sums.waiting > 0 ? qsTr("%1 waiting").arg(sums.waiting) : ""
                        }
                        Sum {
                            visible: text !== ""
                            text: App.downloads.freeSpace >= 0 ? qsTr("%1 free").arg(Qt.locale().formattedDataSize(App.downloads.freeSpace, 1, Locale.DataSizeTraditionalFormat)) : ""
                        }
                    }
                }
                Chip {
                    visible: App.downloads.list.hiddenCount > 0
                    Layout.preferredHeight: Ui.controlHeight
                    Layout.rightMargin: Ui.sp(8)
                    interactive: true
                    checkable: true
                    checked: App.downloads.list.showHidden
                    label: qsTr("Show hidden (%1)").arg(App.downloads.list.hiddenCount)
                    onClicked: App.downloads.list.showHidden = !App.downloads.list.showHidden
                }
                Offered {
                    why: qsTr("Nothing to pause")
                    AppButton {
                        // one that waits for its next try too
                        enabled: App.downloads.active > 0 || App.downloads.failed > App.downloads.failedForGood
                        opacity: enabled ? 1 : 0.42
                        height: Ui.controlHeight
                        flat: true
                        iconName: "pause"
                        text: qsTr("Pause all")
                        wordless: sums.wordless
                        onClicked: App.downloads.pauseAll()
                    }
                }
                Offered {
                    why: qsTr("Nothing is paused")
                    AppButton {
                        enabled: App.downloads.paused > 0
                        opacity: enabled ? 1 : 0.42
                        height: Ui.controlHeight
                        flat: true
                        iconName: "play"
                        text: qsTr("Resume all")
                        wordless: sums.wordless
                        onClicked: App.downloads.resumeAll()
                    }
                }
                Offered {
                    why: qsTr("Nothing has failed")
                    IconButton {
                        size: "large"
                        enabled: App.downloads.failed > 0
                        opacity: enabled ? 1 : 0.42
                        iconName: "refresh-cw"
                        tip: qsTr("Try all failed again")
                        onClicked: App.downloads.retryFailed()
                    }
                }
                Offered {
                    why: qsTr("Nothing to cancel")
                    IconButton {
                        size: "large"
                        enabled: App.downloads.taskCount > 0
                        opacity: enabled ? 1 : 0.42
                        iconName: "x"
                        destructive: true
                        tip: qsTr("Cancel all")
                        onClicked: downloadPage.cancelAll()
                    }
                }
                AppButton {
                    objectName: "cleanupWatched"
                    Layout.leftMargin: Ui.sp(8)
                    Layout.preferredHeight: Ui.controlHeight
                    flat: true
                    iconName: "trash-2"
                    text: qsTr("Clean up watched")
                    wordless: sums.wordless
                    onClicked: downloadPage.cleanUpWatched()
                }
            }
        }

        ListView {
            id: taskList
            // room at both sides for what sticks out of a row
            readonly property real pad: Ui.sp(8)
            readonly property real rowWidth: width - 2 * pad
            readonly property real words: Math.min(Ui.sp(downloadPage.cut.words * 1.25), rowWidth * 0.32)
            // too narrow for a column of figures, which then go under the name
            readonly property bool brief: rowWidth < Ui.sp(downloadPage.cut.left + downloadPage.cut.right + downloadPage.cut.words + downloadPage.cut.figures
                                                            + downloadPage.cut.button + (downloadPage.cut.percent > 0 ? 76 : 0) + 218)
            // as wide as a finished one's facts run, and the same in every row
            readonly property real figures: { void doneMetrics.font; return Math.max(Math.min(Ui.sp(downloadPage.cut.figures), rowWidth * 0.24),
                    Math.min(rowWidth * 0.32, Math.ceil(doneMetrics.advanceWidth([Ui.sizeText(1023.9 * 1048576), Ui.ago(Date.now() / 1000 - 3540), qsTr("watched")].join(" · "))) + 2)) }
            FontMetrics { id: doneMetrics; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.captionSize) } }
            anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; margins: -pad; topMargin: Ui.sp(6); bottomMargin: 0 }
            bottomMargin: Ui.sp(20) + Ui.miniRoom
            clip: true
            activeFocusOnTab: true
            currentIndex: -1
            // each row, a folder or an episode, has its own activate, pauseOrResume and remove
            Keys.onPressed: event => {
                const row = taskList.currentItem
                if (!row || event.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return
                // a held key would run down the list
                if (event.isAutoRepeat && [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space, Qt.Key_Delete].includes(event.key)) {
                    event.accepted = true
                    return
                }
                const asked = App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers))
                if (asked === "toggleWatched" && row[asked]) {
                    if (!event.isAutoRepeat) row[asked]()
                    event.accepted = true
                    return
                }
                const action = event.key === Qt.Key_Return || event.key === Qt.Key_Enter ? "activate"
                             : event.key === Qt.Key_Space ? "pauseOrResume"
                             : event.key === Qt.Key_Delete ? "remove" : ""
                if (action === "") return
                row[action]()
                event.accepted = true
            }
            // a press moves the keyboard's row along, on a row's button too
            PointHandler {
                onActiveChanged: {
                    const at = active ? taskList.indexAt(point.position.x, point.position.y) : -1
                    if (at >= 0) taskList.currentIndex = at
                }
            }
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: true
            model: App.downloads.list
            ScrollBar.vertical: AppScrollBar {
                parent: main
                x: main.width + Ui.sp(10)
                y: taskList.y
                height: taskList.height
            }

            delegate: DelegateChooser {
                role: "isGroup"

                DelegateChoice {
                    roleValue: true
                    Item {
                        id: group
                        Place.slip: downloadPage.cut.slip
                        readonly property Shades pal: Ui.shadesOf(group)
                        required property int index
                        required property string folder
                        required property string title
                        required property string cover
                        required property int count
                        required property int tasks
                        required property int active
                        required property int running
                        required property int paused
                        required property int failed
                        required property int retrying
                        required property int progress
                        required property string stats
                        required property real size
                        required property real at
                        required property bool open
                        required property bool hidden
                        required property int total
                        required property real totalSize
                        // season shared by all its episodes, 0 where they differ or have none
                        required property int season
                        // nothing of its folder follows, as when it is closed
                        required property bool last
                        readonly property bool showsHidden: App.downloads.list.showHidden && hidden
                        readonly property bool head: true
                        readonly property bool hovered: groupHover.hovered

                        width: taskList.width
                        height: face.y + face.height
                        // a cover may hang over the rows below, which a list gives 1
                        z: 2
                        Accessible.role: Accessible.Button
                        Accessible.name: title
                        Accessible.onPressAction: App.downloads.list.setOpen(group.folder, !group.open)

                        function activate() { App.downloads.list.setOpen(group.folder, !group.open) }
                        function pauseOrResume() {
                            if (group.active + group.retrying > 0) App.downloads.pauseAll(group.folder)
                            else if (group.paused > 0 || group.failed > 0) App.downloads.resumeAll(group.folder)
                        }
                        function remove() {
                            if (group.tasks === 0) deleteDialog.made().ask(group.folder, "", group.title, group.total - group.tasks, group.totalSize, 0)
                            else downloadPage.cancelAll(group.folder)
                        }

                        Item {
                            id: face
                            x: taskList.pad
                            y: group.index > 0 ? Ui.sp(downloadPage.cut.above) : 0
                            width: taskList.rowWidth
                            height: Math.max(Ui.sp(downloadPage.cut.head), headRow.implicitHeight + Ui.sp(downloadPage.cut.headTop) + Ui.sp(8))
                            Skinned { anchors.fill: parent; part: "Load"; control: group }
                            Item {
                                anchors { fill: parent; leftMargin: -Ui.sp(7); rightMargin: -Ui.sp(7) }
                                FocusRing { shown: group.ListView.isCurrentItem && taskList.activeFocus; outset: 0 }
                            }
                            HoverHandler { id: groupHover }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: titleMenu.made().show(group.title)
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: App.downloads.list.setOpen(group.folder, !group.open)
                            }
                            ShowItem {
                                visible: group.cover !== "" && !downloadPage.cut.drawn
                                enabled: false
                                x: Ui.sp(downloadPage.cut.coverX)
                                y: Ui.sp(downloadPage.cut.coverY)
                                width: Ui.sp(downloadPage.cut.coverWide)
                                height: Ui.sp(downloadPage.cut.coverHigh)
                                aspectRatio: downloadPage.cut.coverHigh / downloadPage.cut.coverWide
                                named: false
                                showPlayAction: false
                                showAddAction: false
                                image.decodeWidth: 200
                                showTitle: group.title
                                showCover: group.cover
                                // with no rows below it a tall one is no higher than the head
                                transformOrigin: Item.TopLeft
                                scale: group.last && height > face.height ? (face.height - y) / height : 1
                            }
                            GridLayout {
                                id: headRow
                                anchors { fill: parent; leftMargin: Ui.sp(downloadPage.cut.headLeft > 0 ? (group.cover !== "" ? downloadPage.cut.headLeft : 14) : downloadPage.cut.left > 0 || group.cover !== "" ? Math.max(downloadPage.cut.left, downloadPage.cut.coverX + downloadPage.cut.coverWide + 11) : 0)
                                          rightMargin: Ui.sp(downloadPage.cut.right); topMargin: Ui.sp(downloadPage.cut.headTop) }
                                // too narrow beside the buttons, so they take a line of their own
                                readonly property bool stacked: width - headButtons.implicitWidth - columnSpacing < Ui.sp(260)
                                columns: stacked ? 1 : 2
                                columnSpacing: Ui.sp(6)
                                rowSpacing: Ui.sp(4)
                                GridLayout {
                                    id: headWords
                                    Layout.fillWidth: true
                                    // measured apart, since a text that wraps reports only the piece that fits
                                    readonly property real titleWide: { void titleMetrics.font; return Math.ceil(titleMetrics.advanceWidth(group.title)) + 1 }
                                    readonly property real factsWide: { void factsMetrics.font; return Math.ceil(factsMetrics.advanceWidth(facts.plain)) + 1 }
                                    columns: downloadPage.cut.drawn && titleWide + factsWide + columnSpacing <= width ? 2 : 1
                                    rowSpacing: Ui.sp(1)
                                    columnSpacing: Ui.sp(14)
                                    Text {
                                        id: groupTitle
                                        Layout.fillWidth: true
                                        Layout.maximumWidth: parent.columns === 2 ? headWords.titleWide : Number.POSITIVE_INFINITY
                                        text: group.title
                                        color: group.pal.text
                                        font.pixelSize: Ui.tp(downloadPage.cut.name)
                                        wrapMode: Text.Wrap
                                        FontMetrics { id: titleMetrics; font: groupTitle.font }
                                    }
                                    Text {
                                        id: facts
                                        readonly property string said: [group.season > 0 ? qsTr("Season %1").arg(group.season) : "",
                                               group.count === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(group.count),
                                               group.size > 0 ? Ui.sizeText(group.size) : "",
                                               group.running > 0 ? qsTr("%1 downloading").arg(group.running) : "",
                                               group.active > group.running ? qsTr("%1 waiting").arg(group.active - group.running) : "",
                                               group.active > 0 ? group.progress + "%" : "", group.active > 0 ? group.stats : "",
                                               group.tasks > 0 || group.at <= 0 ? "" : Ui.isNow(group.at) ? qsTr("Finished just now") : qsTr("Finished %1").arg(Ui.ago(group.at)),
                                               group.paused > 0 ? qsTr("%1 paused").arg(group.paused) : ""]
                                              .filter(part => part !== "").join(" · ")
                                        readonly property string failedSaid: group.failed > 0 ? qsTr("%1 failed").arg(group.failed) : ""
                                        readonly property string plain: [said, failedSaid].filter(part => part !== "").join(" · ")
                                        Layout.fillWidth: true
                                        Layout.maximumWidth: headWords.factsWide
                                        Layout.preferredWidth: headWords.factsWide
                                        textFormat: Text.StyledText
                                        text: failedSaid === "" ? said : said + " · <font color=\"" + group.pal.bad + "\">" + failedSaid + "</font>"
                                        color: group.pal.sub
                                        font.pixelSize: Ui.tp(Theme.captionSize)
                                        wrapMode: Text.Wrap
                                        FontMetrics { id: factsMetrics; font: facts.font }
                                    }
                                }
                                RowLayout {
                                    id: headButtons
                                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                                    spacing: Ui.sp(6)
                                    IconButton {
                                        visible: group.active + group.retrying > 0
                                        iconName: "pause"
                                        tip: qsTr("Pause")
                                        onClicked: App.downloads.pauseAll(group.folder)
                                    }
                                    IconButton {
                                        readonly property bool retry: group.paused === 0
                                        visible: group.paused > 0 || group.failed > 0
                                        iconName: retry ? "refresh-cw" : "play"
                                        tip: retry ? qsTr("Try again") : qsTr("Resume")
                                        onClicked: App.downloads.resumeAll(group.folder)
                                    }
                                    IconButton {
                                        visible: group.tasks > 0
                                        iconName: "x"
                                        destructive: true
                                        tip: qsTr("Cancel")
                                        onClicked: group.remove()
                                    }
                                    IconButton {
                                        visible: group.total > group.tasks || group.showsHidden
                                        iconName: group.showsHidden ? "eye" : "eye-off"
                                        tip: group.showsHidden ? qsTr("Unhide") : qsTr("Hide from list")
                                        onClicked: {
                                            if (group.showsHidden) {
                                                App.downloads.list.unhide(group.folder, 0)
                                                return
                                            }
                                            const folder = group.folder, mark = App.downloads.list.hide(folder)
                                            Ui.offerUndo(qsTr("Hid “%1”.").arg(group.title), () => App.downloads.list.unhide(folder, mark))
                                        }
                                    }
                                    IconButton {
                                        iconName: "folder-open"
                                        tip: qsTr("Open folder")
                                        onClicked: App.downloads.openFolder(group.folder)
                                    }
                                    IconButton {
                                        iconName: group.open ? "chevron-down" : "chevron-right"
                                        tip: group.open ? qsTr("Collapse") : qsTr("Expand")
                                        onClicked: App.downloads.list.setOpen(group.folder, !group.open)
                                    }
                                    IconButton {
                                        iconName: "trash-2"
                                        destructive: true
                                        tip: qsTr("Delete folder")
                                        onClicked: deleteDialog.made().ask(group.folder, "", group.title, group.total - group.tasks, group.totalSize, group.tasks)
                                    }
                                }
                            }
                        }
                    }
                }

                DelegateChoice {
                    roleValue: false
                    Item {
                        id: episode
                        Place.slip: downloadPage.cut.slip
                        readonly property Shades pal: Ui.shadesOf(episode)
                        required property int index
                        required property string folder
                        required property string title
                        required property string path
                        required property string cover
                        required property string showLink
                        required property int status
                        required property int progress
                        required property string progressText
                        required property string stats
                        required property string detail
                        required property int taskRow
                        required property real size
                        required property real at
                        required property bool hidden
                        required property bool watched
                        required property bool retrying
                        required property string source
                        required property bool last
                        readonly property bool isTask: taskRow >= 0
                        readonly property bool failed: status === DownloadTask.Failed
                        readonly property bool stopped: failed || status === DownloadTask.Paused
                        readonly property string stage: !isTask ? "done"
                            : ({ [DownloadTask.Queued]: "waiting", [DownloadTask.Running]: "running", [DownloadTask.Paused]: "paused", [DownloadTask.Failed]: "failed" })[status] ?? "done"
                        readonly property bool head: false
                        readonly property bool hovered: episodeHover.hovered
                        readonly property bool ticked: !isTask && downloadPage.cut.tick
                        readonly property bool worded: !isTask && downloadPage.cut.says
                        readonly property bool calls: downloadPage.cut.calls && (failed || !isTask && !watched)
                        readonly property bool quiet: true

                        width: taskList.width
                        height: rowWords.implicitHeight > Ui.sp(downloadPage.cut.row - 4) ? rowWords.implicitHeight + Ui.sp(8) : Ui.sp(downloadPage.cut.row)
                        opacity: hidden ? 0.6 : 1

                        function activate() {
                            if (episode.isTask) return
                            App.playlist.openUrl(Ui.fileUrl(episode.path), true)
                        }
                        function toggleWatched() { if (!episode.isTask) App.markDownload(episode.path, !episode.watched) }
                        function pauseOrResume() {
                            if (!episode.isTask) return
                            if (episode.stopped && !episode.retrying) App.downloads.resumeTask(episode.taskRow)
                            else App.downloads.pauseTask(episode.taskRow)
                        }
                        function remove() {
                            // a finished one asks before it goes to the Recycle Bin, Cancel focused
                            if (!episode.isTask) {
                                deleteDialog.made().ask(episode.folder, episode.path, episode.title, 1, episode.size, 0)
                                return
                            }
                            const held = App.downloads.holdCancel(episode.taskRow)
                            Ui.offerUndo(qsTr("Cancelled “%1”.").arg(episode.title),
                                         () => App.downloads.undoCancel(held), () => App.downloads.settleCancel(held))
                        }

                        Item {
                            anchors { fill: parent; leftMargin: taskList.pad; rightMargin: taskList.pad }
                            Skinned { anchors.fill: parent; part: "Load"; control: episode }
                        }
                        Item {
                            anchors { fill: parent; leftMargin: Ui.sp(1); rightMargin: Ui.sp(1) }
                            FocusRing { shown: episode.ListView.isCurrentItem && taskList.activeFocus; outset: 0 }
                        }
                        HoverHandler { id: episodeHover }

                        RowLayout {
                            id: rowWords
                            anchors { fill: parent; leftMargin: taskList.pad + Ui.sp(downloadPage.cut.left); rightMargin: taskList.pad + Ui.sp(downloadPage.cut.right) }
                            spacing: Ui.sp(14)

                            ColumnLayout {
                                Layout.fillWidth: taskList.brief || !line.visible && !episode.ticked && !episode.worded
                                Layout.leftMargin: episode.isTask ? 0 : Ui.sp(downloadPage.cut.done)
                                Layout.preferredWidth: taskList.words
                                Layout.maximumWidth: !taskList.brief && (line.visible || episode.ticked || episode.worded) ? taskList.words : Number.POSITIVE_INFINITY
                                spacing: 0
                                Text {
                                    id: episodeTitle
                                    Layout.fillWidth: true
                                    text: episode.title
                                    color: episode.failed ? episode.pal.bad : episode.pal.text
                                    font.pixelSize: Ui.tp(Theme.bodySize)
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    HoverHandler { id: episodeTitleHover }
                                    Loader {
                                        active: episodeTitleHover.hovered
                                        sourceComponent: AppToolTip { parent: episodeTitle; text: Ui.nativePath(episode.path); visible: true }
                                    }
                                    TapHandler {
                                        acceptedButtons: Qt.RightButton
                                        onTapped: titleMenu.made().show(episode.title)
                                    }
                                }
                                Text {
                                    id: second
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    HoverHandler { id: secondHover }
                                    Loader {
                                        active: secondHover.hovered && second.truncated
                                        sourceComponent: AppToolTip { parent: second; text: second.text; visible: true }
                                    }
                                    text: taskList.brief ? figures.text
                                        : !episode.isTask ? "" : [episode.source, episode.stage === "running" && episode.progress > 0 ? episode.progressText : ""]
                                                                 .filter(part => part !== "").join(" · ")
                                    color: taskList.brief ? figures.color : episode.pal.sub
                                    font.pixelSize: Ui.tp(15)
                                    elide: Text.ElideRight
                                }
                            }
                            ProgressLine {
                                id: line
                                visible: episode.isTask || downloadPage.cut.doneBar
                                Layout.fillWidth: true
                                Layout.minimumWidth: Ui.sp(40)
                                Layout.maximumWidth: taskList.brief ? Ui.sp(90) : Number.POSITIVE_INFINITY
                                implicitHeight: Ui.sp(downloadPage.cut.bar)
                                progress: episode.isTask ? episode.progress / 100 : 1
                                stage: episode.stage
                            }
                            Loader {
                                visible: active
                                active: episode.ticked
                                Layout.preferredWidth: Ui.sp(17)
                                Layout.preferredHeight: Ui.sp(17)
                                Layout.rightMargin: -Ui.sp(5)
                                sourceComponent: Skinned { part: "Seen"; control: episode }
                            }
                            Text {
                                visible: episode.worded && !taskList.brief
                                Layout.fillWidth: true
                                text: episode.watched ? qsTr("Watched") : qsTr("Downloaded")
                                color: episode.pal.text
                                font.pixelSize: Ui.tp(Theme.captionSize)
                                elide: Text.ElideRight
                            }
                            Text {
                                visible: downloadPage.cut.percent > 0
                                Layout.preferredWidth: Ui.sp(62)
                                horizontalAlignment: Text.AlignRight
                                text: episode.isTask && episode.stage !== "waiting" && episode.progress > 0 ? episode.progress + " %" : ""
                                color: episode.failed ? episode.pal.bad : episode.pal.text
                                font.pixelSize: Ui.tp(downloadPage.cut.percent)
                            }
                            Text {
                                id: figures
                                visible: !taskList.brief
                                Layout.fillWidth: episode.ticked
                                // what stopped one takes a second line, so every bar ends at one place
                                Layout.preferredWidth: taskList.figures
                                Layout.maximumWidth: episode.ticked ? Number.POSITIVE_INFINITY : taskList.figures
                                text: (!episode.isTask ? [episode.size > 0 ? Ui.sizeText(episode.size) : "", Ui.ago(episode.at), episode.watched && !episode.worded ? qsTr("watched") : ""]
                                       : episode.stage === "waiting" ? [qsTr("Waiting")]
                                       : [episode.progress > 0 && downloadPage.cut.percent === 0 ? episode.progress + "%" : "",
                                          episode.stage === "running" && episode.progress > 0 ? episode.stats : episode.progressText])
                                      .filter(part => part !== "").join(" · ")
                                color: episode.failed ? episode.pal.bad : episode.pal.sub
                                font.pixelSize: Ui.tp(Theme.captionSize)
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                HoverHandler { id: figuresHover }
                                Loader {
                                    active: figuresHover.hovered && figures.truncated
                                    sourceComponent: AppToolTip { parent: figures; text: figures.text; visible: true }
                                }
                            }
                            AppButton {
                                secondary: !episode.calls
                                compact: true
                                Layout.preferredWidth: Ui.sp(downloadPage.cut.button)
                                iconName: ({ running: "pause", failed: "refresh-cw" })[episode.stage] ?? "play"
                                text: ({ running: qsTr("Pause"), waiting: qsTr("Start now"), paused: qsTr("Resume"), failed: qsTr("Try again") })[episode.stage] ?? qsTr("Play")
                                onClicked: {
                                    if (!episode.isTask) episode.activate()
                                    else if (episode.stage === "waiting") App.downloads.startNow(episode.taskRow)
                                    else if (episode.retrying) App.downloads.resumeTask(episode.taskRow)
                                    else episode.pauseOrResume()
                                }
                            }
                            RowLayout {
                                Layout.preferredWidth: Ui.sp(102)
                                Layout.maximumWidth: Ui.sp(102)
                                spacing: 0
                                Item { Layout.fillWidth: true }
                                IconButton {
                                    visible: episode.failed && episode.detail !== ""
                                    iconName: "circle-alert"
                                    tip: qsTr("Details")
                                    onClicked: {
                                        const dialog = detailsDialog.made()
                                        dialog.name = episode.title
                                        dialog.reason = episode.progressText
                                        dialog.detail = episode.detail
                                        dialog.open()
                                    }
                                }
                                IconButton {
                                    visible: episode.stage === "waiting" || episode.retrying
                                    iconName: "pause"
                                    tip: qsTr("Pause")
                                    onClicked: episode.pauseOrResume()
                                }
                                IconButton {
                                    visible: !episode.isTask && App.playlist.playingList !== episode.folder
                                             && (episode.showLink === "" || App.playlist.playingList !== episode.showLink)
                                    iconName: "list-plus"
                                    tip: qsTr("Queue")
                                    onClicked: App.playlist.queueDownloaded(episode.path)
                                }
                                IconButton {
                                    visible: !episode.isTask
                                    iconName: "folder"
                                    tip: qsTr("Show in folder")
                                    onClicked: App.downloads.showInFolder(episode.path)
                                }
                                IconButton {
                                    iconName: "trash-2"
                                    destructive: true
                                    tip: episode.isTask ? qsTr("Cancel") : qsTr("Delete")
                                    onClicked: episode.remove()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    EmptyState {
        readonly property int hidden: App.downloads.list.hiddenCount
        y: main.y + head.y + head.height + Ui.sp(14)
        width: parent.width - downloadPage.side
        height: parent.height - y
        visible: taskList.count === 0
        scene: "downloads"
        title: hidden > 0 ? qsTr("All downloads are hidden") : qsTr("No downloads")
        hint: hidden > 0 ? "" : qsTr("Queue episodes from a show's page, or paste a link above.")
        actionText: hidden > 0 ? qsTr("Show hidden (%1)").arg(hidden) : ""
        onActionTriggered: App.downloads.list.showHidden = true
    }

    component Sum: Text {
        id: sum
        property string longest
        width: { void room.font.pixelSize; return Math.ceil(Math.max(implicitWidth, room.advanceWidth(longest))) }
        height: Ui.controlHeight
        verticalAlignment: Text.AlignVCenter
        opacity: x + width <= (parent?.parent?.width ?? 0) ? 1 : 0
        color: Theme.textMuted
        font.pixelSize: Ui.tp(Theme.metadataSize)
        FontMetrics { id: room; font: sum.font }
    }
    component Offered: Item {
        id: offered
        property string why
        default property alias content: slot.data
        implicitWidth: slot.childrenRect.width
        implicitHeight: Ui.controlHeight
        Item { id: slot; anchors.fill: parent }
        HoverHandler { id: over; enabled: !(slot.children[0]?.enabled ?? true) }
        Loader {
            active: over.enabled && over.hovered
            sourceComponent: AppToolTip { parent: offered; text: offered.why; visible: true }
        }
    }
}

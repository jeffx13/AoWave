pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQml.Models
import App

Item {
    id: downloadPage
    // / goes to the link field, and the arrows into the list
    Keys.onPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return
        // a text field keeps its own arrows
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
    onVisibleChanged: if (visible) App.downloads.pruneMissing()
    LabelMenu { id: titleMenu }
    Component.onCompleted: App.downloads.pruneMissing()

    function sizeText(bytes) { return Qt.locale().formattedDataSize(bytes) }
    function nativePath(path) { return String(path).replace(/\//g, "\\") }
    function cleanUpWatched() {
        cleanupDialog.files = App.library.watchedFilesUnder(App.settings.downloadDir)
        cleanupDialog.open()
    }

    FolderDialog {
        id: folderDialog
        currentFolder: Ui.fileUrl(workDirField.text)
        onAccepted: {
            App.settings.downloadDir = Ui.localPath(selectedFolder)
            workDirField.text = App.settings.downloadDir
            workDirField.rejected = false
        }
    }
    HoverHandler {
        cursorShape: Qt.ArrowCursor
    }

    AppPopup {
        id: cleanupDialog
        property var files: []
        readonly property string size: downloadPage.sizeText(files.reduce((sum, file) => sum + file.size, 0))
        modal: true
        focus: true
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: Math.min(480, parent ? parent.width - 60 : 480)
        padding: 18
        // Enter lands on Cancel, so deleting takes a click or Tab
        onOpened: cleanupCancel.forceActiveFocus(Qt.TabFocusReason)

        contentItem: ColumnLayout {
            spacing: 14

            Text {
                Layout.fillWidth: true
                text: qsTr("Clean up watched downloads")
                color: Theme.textPrimary
                font.pixelSize: Ui.sp(Theme.bodySize)
                font.weight: Font.DemiBold
            }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.textSecondary
                font.pixelSize: Ui.sp(Theme.bodySize)
                text: cleanupDialog.files.length === 0
                      ? qsTr("No watched episodes in the download folder. An episode counts as watched past Settings > Player > Mark watched at.")
                      : cleanupDialog.files.length === 1
                        ? qsTr("Move 1 watched episode (%1) to the Recycle Bin?").arg(cleanupDialog.size)
                        : qsTr("Move %1 watched episodes (%2) to the Recycle Bin?").arg(cleanupDialog.files.length).arg(cleanupDialog.size)
            }
            RowLayout {
                spacing: 8
                Item { Layout.fillWidth: true }
                AppButton {
                    id: cleanupCancel
                    secondary: true
                    text: cleanupDialog.files.length > 0 ? qsTr("Cancel") : qsTr("Close")
                    onClicked: cleanupDialog.close()
                }
                AppButton {
                    visible: cleanupDialog.files.length > 0
                    text: qsTr("Move to Recycle Bin")
                    onClicked: {
                        App.library.trashFiles(cleanupDialog.files.map(file => file.path))
                        App.downloads.pruneMissing()
                        cleanupDialog.close()
                    }
                }
            }
        }
    }

    AppPopup {
        id: deleteDialog
        property string folder: ""
        property string path: ""
        property string name: ""
        property int files: 0
        property real size: 0
        property int unfinished: 0
        function ask(folder, path, name, files, size, unfinished) {
            deleteDialog.folder = folder
            deleteDialog.path = path
            deleteDialog.name = name
            deleteDialog.files = files
            deleteDialog.size = size
            deleteDialog.unfinished = unfinished
            open()
        }
        modal: true
        focus: true
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: Math.min(480, parent ? parent.width - 60 : 480)
        padding: 18
        onOpened: deleteCancel.forceActiveFocus(Qt.TabFocusReason)

        contentItem: ColumnLayout {
            spacing: 14

            Text {
                Layout.fillWidth: true
                text: qsTr("Delete “%1”").arg(deleteDialog.name)
                color: Theme.textPrimary
                font.pixelSize: Ui.sp(Theme.bodySize)
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.textSecondary
                font.pixelSize: Ui.sp(Theme.bodySize)
                text: {
                    const files = deleteDialog.files, unfinished = deleteDialog.unfinished
                    const size = downloadPage.sizeText(deleteDialog.size)
                    if (files === 0)
                        return unfinished === 1 ? qsTr("Delete 1 unfinished download?")
                                                : qsTr("Delete %1 unfinished downloads?").arg(unfinished)
                    return (files === 1 ? qsTr("Move 1 episode (%1) to the Recycle Bin?").arg(size)
                                        : qsTr("Move %1 episodes (%2) to the Recycle Bin?").arg(files).arg(size))
                           + (unfinished === 0 ? "" : " " + (unfinished === 1 ? qsTr("1 unfinished download is deleted too.")
                                                                              : qsTr("%1 unfinished downloads are deleted too.").arg(unfinished)))
                }
            }
            RowLayout {
                spacing: 8
                Item { Layout.fillWidth: true }
                AppButton {
                    id: deleteCancel
                    secondary: true
                    text: qsTr("Cancel")
                    onClicked: deleteDialog.close()
                }
                AppButton {
                    text: deleteDialog.files > 0 ? qsTr("Move to Recycle Bin") : qsTr("Delete")
                    onClicked: {
                        App.downloads.deleteDownloads(deleteDialog.folder, deleteDialog.path)
                        deleteDialog.close()
                    }
                }
            }
        }
    }

    AppPopup {
        id: detailsDialog
        property string name: ""
        property string reason: ""
        property string detail: ""
        modal: true
        focus: true
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: Math.min(720, parent ? parent.width - 60 : 720)
        padding: 18

        contentItem: ColumnLayout {
            spacing: 12

            Text {
                Layout.fillWidth: true
                text: detailsDialog.name
                color: Theme.textPrimary
                font.pixelSize: Ui.sp(Theme.bodySize)
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                text: detailsDialog.reason
                color: Theme.textWarning
                font.pixelSize: Ui.sp(Theme.bodySize)
                wrapMode: Text.Wrap
            }
            ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(detailText.implicitHeight + 16, Ui.sp(320))
                clip: true
                ScrollBar.vertical: AppScrollBar {}
                TextArea {
                    id: detailText
                    text: detailsDialog.detail
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    font.family: Theme.monoFamily
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    color: Theme.textSecondary
                    selectionColor: Theme.selection
                    selectedTextColor: color
                    background: Rectangle { radius: 8; color: Theme.surfaceDeep }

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
                    onClicked: detailsDialog.close()
                }
            }
        }
    }

    property string submitted: ""
    function download() {
        // without a name, a site's link takes the show's title and any other link its file name
        if (urlField.text === "") {
            urlField.forceActiveFocus()
            return
        }
        submitted = urlField.text
        if (!App.downloads.downloadLink(nameField.text, urlField.text, Ui.qualityHeights[qualityBox.currentIndex])) submitted = ""
    }
    Connections {
        target: App.downloads
        function onQueued(added) {
            if (downloadPage.submitted === "" || urlField.text !== downloadPage.submitted) return
            if (added > 0) {
                nameField.clear()
                urlField.clear()
            }
            downloadPage.submitted = ""
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        PageHeader {
            Layout.bottomMargin: 2
            title: qsTr("Downloads")
            AppButton {
                objectName: "cleanupWatched"
                visible: taskList.count > 0 || App.downloads.list.hiddenCount > 0
                text: qsTr("Clean up watched")
                secondary: true
                compact: true
                onClicked: downloadPage.cleanUpWatched()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Ui.controlHeight
            Layout.maximumHeight: Ui.controlHeight
            spacing: 6

            AppTextField {
                id: workDirField
                text: App.settings.downloadDir
                fontSize: Theme.bodySize
                placeholderText: qsTr("Download folder")
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: Ui.sp(120)
                property bool rejected: false
                onTextEdited: rejected = false
                onEditingFinished: {
                    rejected = text.trim() !== "" && !App.settings.commitDownloadDir(text)
                    if (!rejected) text = App.settings.downloadDir
                }
            }

            AppButton {
                text: qsTr("Browse")
                secondary: true
                Layout.fillHeight: true
                onClicked: folderDialog.open()
            }

            IconButton {
                size: "large"
                iconName: "folder"
                tip: qsTr("Open folder")
                onClicked: App.downloads.openFolder(App.settings.downloadDir)
            }

            IconButton {
                id: optionsButton
                size: "large"
                iconName: "settings"
                tip: qsTr("Download options")
                active: optionsPopup.visible
                onClicked: optionsPopup.toggle()

                AppPopup {
                    id: optionsPopup
                    toggledByParent: true
                    x: optionsButton.width - width
                    y: optionsButton.height + 6
                    width: Ui.sp(340)
                    padding: 14

                    contentItem: ColumnLayout {
                        spacing: 10

                        RowLayout {
                            spacing: 8
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Downloads at once")
                                color: Theme.textSecondary
                                font.pixelSize: Ui.sp(Theme.bodySize)
                                elide: Text.ElideRight
                            }
                            AppSpinBox {
                                from: 1
                                to: 8
                                value: App.downloads.maxDownloads
                                onValueModified: App.downloads.maxDownloads = value
                                Layout.preferredWidth: Ui.sp(104)
                                Layout.preferredHeight: Ui.sp(34)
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
                                    font.pixelSize: Ui.sp(Theme.bodySize)
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("Applies to downloads that start next")
                                    color: Theme.textMuted
                                    font.pixelSize: Ui.sp(Theme.compactSize)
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
                                Layout.preferredHeight: Ui.sp(34)
                                onTextEdited: rejected = false
                                onEditingFinished: {
                                    rejected = !App.settings.commitMaxSpeed(text)
                                    if (!rejected) text = App.settings.maxSpeed
                                }
                            }
                        }
                        Text {
                            visible: speedField.rejected
                            Layout.fillWidth: true
                            text: qsTr("Use a number with K, M or G, like 5M.")
                            color: Theme.textWarning
                            font.pixelSize: Ui.sp(Theme.compactSize)
                            wrapMode: Text.Wrap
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
            font.pixelSize: Ui.sp(Theme.compactSize)
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Ui.controlHeight
            Layout.maximumHeight: Ui.controlHeight
            spacing: 6

            AppTextField {
                id: nameField
                fontSize: Theme.bodySize
                placeholderText: qsTr("Filename (optional)")
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 3
                Layout.minimumWidth: Ui.sp(80)
                onAccepted: urlField.text === "" ? urlField.forceActiveFocus() : downloadPage.download()
            }

            AppTextField {
                id: urlField
                fontSize: Theme.bodySize
                placeholderText: qsTr("m3u8 / video URL")
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 6
                Layout.minimumWidth: Ui.sp(120)
                onAccepted: downloadPage.download()
            }

            AppComboBox {
                id: qualityBox
                // starts at Maximum quality and sets only the downloads started here
                model: Ui.qualityHeights.map(Ui.qualityName)
                currentIndex: Math.max(0, Ui.qualityHeights.indexOf(App.settings.maxHeight))
                Layout.fillHeight: true
            }

            AppButton {
                text: qsTr("Download")
                fontSize: Theme.bodySize
                enabled: urlField.text !== ""
                Layout.fillHeight: true
                onClicked: downloadPage.download()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: App.downloads.taskCount > 0 || App.downloads.list.hiddenCount > 0
            spacing: 2

            Text {
                Layout.fillWidth: true
                text: App.downloads.taskCount === 0 ? ""
                      : (App.downloads.taskCount === 1 ? qsTr("1 download") : qsTr("%1 downloads").arg(App.downloads.taskCount))
                        + (App.downloads.overview ? " · " + App.downloads.overview : "")
                color: Theme.textSecondary
                font.pixelSize: Ui.sp(Theme.bodySize)
                elide: Text.ElideRight
            }
            Text {
                id: hiddenLabel
                visible: App.downloads.list.hiddenCount > 0
                text: qsTr("Show hidden (%1)").arg(App.downloads.list.hiddenCount)
                color: Theme.textMuted
                font.pixelSize: Ui.sp(Theme.compactSize)
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: App.downloads.list.showHidden = !App.downloads.list.showHidden }
            }
            AppSwitch {
                visible: App.downloads.list.hiddenCount > 0
                Layout.rightMargin: 6
                Accessible.name: hiddenLabel.text
                checked: App.downloads.list.showHidden
                onToggled: App.downloads.list.showHidden = checked
            }
            IconButton {
                visible: App.downloads.active > 0
                iconName: "pause"
                tip: qsTr("Pause all")
                onClicked: App.downloads.pauseAll()
            }
            IconButton {
                visible: App.downloads.paused > 0
                iconName: "play"
                tip: qsTr("Resume all")
                onClicked: App.downloads.resumeAll()
            }
            IconButton {
                visible: App.downloads.failed > 0
                iconName: "refresh-cw"
                iconColor: Theme.warning
                tip: qsTr("Retry all failed")
                onClicked: App.downloads.retryFailed()
            }
            IconButton {
                visible: App.downloads.taskCount > 0
                iconName: "x"
                destructive: true
                tip: qsTr("Cancel all")
                onClicked: {
                    const held = App.downloads.holdCancel(-1)
                    if (held.length > 0)
                        Ui.offerUndo(held.length === 1 ? qsTr("Cancelled 1 download.") : qsTr("Cancelled %1 downloads.").arg(held.length),
                                          () => App.downloads.undoCancel(held), () => App.downloads.settleCancel(held))
                }
            }
        }

        ListView {
            id: taskList
            Layout.fillWidth: true
            Layout.fillHeight: true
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
                const action = event.key === Qt.Key_Return || event.key === Qt.Key_Enter ? "activate"
                             : event.key === Qt.Key_Space ? "pauseOrResume"
                             : event.key === Qt.Key_Delete ? "remove" : ""
                if (action === "") return
                row[action]()
                event.accepted = true
            }
            spacing: 4
            boundsBehavior: Flickable.StopAtBounds
            model: App.downloads.list
            readonly property real rowWidth: width - Ui.sp(Theme.scrollbarGutter)

            ScrollBar.vertical: AppScrollBar { width: 6 }

            EmptyState {
                parent: taskList
                anchors.centerIn: parent
                visible: taskList.count === 0
                icon: "download"
                title: qsTr("No downloads")
                hint: qsTr("Queue episodes from a show's page, or paste a video URL above.")
            }

            delegate: DelegateChooser {
                role: "isGroup"

                DelegateChoice {
                    roleValue: true
                    Card {
                        id: group
                        required property string folder
                        required property string title
                        required property string cover
                        required property int count
                        required property int tasks
                        required property int active
                        required property int paused
                        required property int failed
                        required property int progress
                        required property string stats
                        required property real size
                        required property real at
                        required property bool open
                        required property bool hidden
                        required property int total
                        required property real totalSize
                        readonly property bool showsHidden: App.downloads.list.showHidden && hidden

                        width: taskList.rowWidth
                        height: groupRow.implicitHeight + 20
                        radius: 10
                        color: groupHover.hovered ? Theme.surfaceAlt : Theme.surface
                        Accessible.role: Accessible.Button
                        Accessible.name: title
                        Accessible.onPressAction: App.downloads.list.setOpen(group.folder, !group.open)

                        // the list's keys: Enter opens or closes, Space pauses or resumes, Delete cancels
                        function activate() { App.downloads.list.setOpen(group.folder, !group.open) }
                        function pauseOrResume() {
                            if (group.active > 0) App.downloads.pauseAll(group.folder)
                            else if (group.paused > 0 || group.failed > 0) App.downloads.resumeAll(group.folder)
                        }
                        function remove() {
                            const held = App.downloads.holdCancel(-1, group.folder)
                            if (held.length > 0)
                                Ui.offerUndo(held.length === 1 ? qsTr("Cancelled 1 download.") : qsTr("Cancelled %1 downloads.").arg(held.length),
                                             () => App.downloads.undoCancel(held), () => App.downloads.settleCancel(held))
                        }
                        FocusRing { shown: group.ListView.isCurrentItem && taskList.activeFocus; radius: 10 }

                        HoverHandler { id: groupHover }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: titleMenu.show(group.title)
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: App.downloads.list.setOpen(group.folder, !group.open)
                        }

                        RowLayout {
                            id: groupRow
                            anchors { fill: parent; leftMargin: 6; rightMargin: 8; topMargin: 10; bottomMargin: 10 }
                            spacing: 10

                            IconButton {
                                iconName: group.open ? "chevron-down" : "chevron-right"
                                tip: group.open ? qsTr("Collapse") : qsTr("Expand")
                                onClicked: App.downloads.list.setOpen(group.folder, !group.open)
                            }
                            CoverTile {
                                visible: group.cover !== ""
                                Layout.preferredWidth: Ui.sp(38)
                                Layout.preferredHeight: Ui.sp(54)
                                source: group.cover
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    id: groupTitle
                                    Layout.fillWidth: true
                                    text: group.title
                                    color: Theme.textPrimary
                                    font.pixelSize: Ui.sp(Theme.bodySize)
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    HoverHandler { id: titleHover }
                                    Loader {
                                        active: titleHover.hovered && groupTitle.truncated
                                        sourceComponent: AppToolTip { parent: groupTitle; text: downloadPage.nativePath(group.folder); visible: true }
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: [group.count === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(group.count),
                                           group.size > 0 ? downloadPage.sizeText(group.size) : "",
                                           group.at > 0 ? qsTr("Last %1").arg(Ui.ago(group.at)) : ""]
                                          .filter(part => part !== "").join(" · ")
                                    color: Theme.textMuted
                                    font.pixelSize: Ui.sp(Theme.compactSize)
                                    elide: Text.ElideRight
                                }
                                RowLayout {
                                    visible: group.tasks > 0
                                    spacing: 8
                                    Text {
                                        visible: group.active > 0
                                        text: [qsTr("%1 downloading").arg(group.active), group.progress + "%", group.stats]
                                              .filter(part => part !== "").join(" · ")
                                        color: Theme.textAccent
                                        font.pixelSize: Ui.sp(Theme.compactSize)
                                    }
                                    Text {
                                        visible: group.paused > 0
                                        text: qsTr("%1 paused").arg(group.paused)
                                        color: Theme.textMuted
                                        font.pixelSize: Ui.sp(Theme.compactSize)
                                    }
                                    Text {
                                        visible: group.failed > 0
                                        text: qsTr("%1 failed").arg(group.failed)
                                        color: Theme.textWarning
                                        font.pixelSize: Ui.sp(Theme.compactSize)
                                    }
                                }
                            }
                            IconButton {
                                visible: group.active > 0
                                iconName: "pause"
                                tip: qsTr("Pause")
                                onClicked: App.downloads.pauseAll(group.folder)
                            }
                            IconButton {
                                readonly property bool retry: group.paused === 0
                                visible: group.paused > 0 || group.failed > 0
                                iconName: retry ? "refresh-cw" : "play"
                                iconColor: retry ? Theme.warning : Theme.textSecondary
                                tip: retry ? qsTr("Retry") : qsTr("Resume")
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
                                iconName: "folder-open"
                                tip: qsTr("Open folder")
                                onClicked: App.downloads.openFolder(group.folder)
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
                                iconName: "trash-2"
                                destructive: true
                                tip: qsTr("Delete folder")
                                onClicked: deleteDialog.ask(group.folder, "", group.title, group.total - group.tasks, group.totalSize, group.tasks)
                            }
                        }
                    }
                }

                DelegateChoice {
                    roleValue: false
                    Item {
                        id: episode
                        required property string folder
                        required property string title
                        required property string path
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
                        required property string source
                        readonly property bool isTask: taskRow >= 0
                        readonly property bool failed: status === DownloadTask.Failed
                        readonly property bool stopped: failed || status === DownloadTask.Paused

                        width: taskList.rowWidth
                        height: episodeCol.implicitHeight + 14
                        opacity: hidden ? 0.6 : 1

                        // the list's keys: Enter plays, Space pauses or resumes, Delete cancels
                        function activate() {
                            if (episode.isTask) return
                            App.playlist.openUrl(Ui.fileUrl(episode.path), true)
                            Ui.gotoPage(MainWindow.Player)
                        }
                        function pauseOrResume() {
                            if (!episode.isTask) return
                            if (episode.stopped) App.downloads.resumeTask(episode.taskRow)
                            else App.downloads.pauseTask(episode.taskRow)
                        }
                        function remove() {
                            // a finished one asks before it goes to the Recycle Bin, Cancel focused
                            if (!episode.isTask) {
                                deleteDialog.ask(episode.folder, episode.path, episode.title, 1, episode.size, 0)
                                return
                            }
                            const held = App.downloads.holdCancel(episode.taskRow)
                            Ui.offerUndo(qsTr("Cancelled “%1”.").arg(episode.title),
                                         () => App.downloads.undoCancel(held), () => App.downloads.settleCancel(held))
                        }

                        HoverHandler { id: episodeHover }
                        Rectangle {
                            anchors { fill: parent; leftMargin: Ui.sp(36) }
                            radius: 8
                            color: episodeHover.hovered ? Theme.hoverFill : "transparent"
                            FocusRing { shown: episode.ListView.isCurrentItem && taskList.activeFocus; radius: 8 }
                        }

                        ColumnLayout {
                            id: episodeCol
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                      leftMargin: Ui.sp(48); rightMargin: 8 }
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                AppIcon {
                                    name: !episode.isTask ? "download-done" : episode.failed ? "circle-alert"
                                        : episode.stopped ? "pause" : "download"
                                    size: 17
                                    color: !episode.isTask ? Theme.success : episode.failed ? Theme.warning : Theme.textSecondary
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        id: episodeTitle
                                        Layout.fillWidth: true
                                        text: episode.title
                                        color: Theme.textPrimary
                                        font.pixelSize: Ui.sp(Theme.bodySize)
                                        elide: Text.ElideRight
                                        HoverHandler { id: episodeTitleHover }
                                        Loader {
                                            active: episodeTitleHover.hovered
                                            sourceComponent: AppToolTip { parent: episodeTitle; text: downloadPage.nativePath(episode.path); visible: true }
                                        }
                                        TapHandler {
                                            acceptedButtons: Qt.RightButton
                                            onTapped: titleMenu.show(episode.title)
                                        }
                                    }
                                    Text {
                                        id: episodeLine
                                        Layout.fillWidth: true
                                        text: (episode.isTask ? [episode.progressText, episode.source]
                                                              : [Ui.ago(episode.at), episode.size > 0 ? downloadPage.sizeText(episode.size) : ""])
                                              .filter(part => part !== "").join(" · ")
                                        color: episode.failed ? Theme.textWarning : Theme.textMuted
                                        font.pixelSize: Ui.sp(Theme.compactSize)
                                        elide: Text.ElideRight
                                        HoverHandler { id: lineHover }
                                        Loader {
                                            active: lineHover.hovered && episodeLine.truncated
                                            sourceComponent: AppToolTip { parent: episodeLine; text: episodeLine.text; visible: true }
                                        }
                                    }
                                }
                                Text {
                                    visible: episode.isTask && episode.stats !== "" && !episode.stopped
                                    text: episode.stats
                                    color: Theme.textSecondary
                                    font.pixelSize: Ui.sp(Theme.compactSize)
                                }

                                IconButton {
                                    visible: episode.isTask && episode.failed && episode.detail !== ""
                                    iconName: "details"
                                    tip: qsTr("Details")
                                    onClicked: {
                                        detailsDialog.name = episode.title
                                        detailsDialog.reason = episode.progressText
                                        detailsDialog.detail = episode.detail
                                        detailsDialog.open()
                                    }
                                }
                                IconButton {
                                    visible: episode.isTask
                                    iconName: episode.failed ? "refresh-cw" : episode.stopped ? "play" : "pause"
                                    iconColor: episode.failed ? Theme.warning : Theme.textSecondary
                                    tip: episode.failed ? qsTr("Retry") : episode.stopped ? qsTr("Resume") : qsTr("Pause")
                                    onClicked: episode.pauseOrResume()
                                }
                                IconButton {
                                    visible: episode.isTask
                                    iconName: "x"
                                    destructive: true
                                    tip: qsTr("Cancel")
                                    onClicked: episode.remove()
                                }

                                AppButton {
                                    visible: !episode.isTask
                                    text: qsTr("Play")
                                    compact: true
                                    onClicked: episode.activate()
                                }
                                AppButton {
                                    visible: !episode.isTask && App.playlist.playingList !== episode.folder
                                             && (episode.showLink === "" || App.playlist.playingList !== episode.showLink)
                                    text: qsTr("Queue")
                                    secondary: true
                                    compact: true
                                    onClicked: App.playlist.queueDownloaded(episode.path)
                                }
                                IconButton {
                                    visible: !episode.isTask
                                    iconName: "folder"
                                    tip: qsTr("Show in folder")
                                    onClicked: App.downloads.showInFolder(episode.path)
                                }
                                IconButton {
                                    visible: !episode.isTask
                                    iconName: "trash-2"
                                    destructive: true
                                    tip: qsTr("Delete")
                                    onClicked: deleteDialog.ask(episode.folder, episode.path, episode.title, 1, episode.size, 0)
                                }
                            }

                            ProgressBar {
                                id: taskProgress
                                visible: episode.isTask
                                Layout.fillWidth: true
                                Layout.leftMargin: Ui.sp(27)
                                Layout.rightMargin: 6
                                from: 0
                                to: 100
                                value: episode.progress
                                // a queued one waits with an empty bar, so the sweep means work
                                indeterminate: episode.progress === 0 && episode.status === DownloadTask.Running

                                background: Rectangle {
                                    implicitHeight: 5
                                    radius: 3
                                    color: Theme.border
                                }

                                contentItem: Item {
                                    implicitHeight: 5
                                    clip: true
                                    Rectangle {
                                        visible: !taskProgress.indeterminate
                                        width: taskProgress.visualPosition * parent.width
                                        height: parent.height
                                        radius: 3
                                        color: episode.failed ? Theme.warning : episode.stopped ? Theme.textMuted : Theme.accent
                                    }
                                    Rectangle {
                                        id: sweep
                                        property real phase: 0
                                        visible: taskProgress.indeterminate
                                        width: parent.width * 0.3
                                        height: parent.height
                                        radius: 3
                                        x: Theme.reduceMotion ? 0 : -width + phase * (parent.width + width)
                                        color: Theme.accent
                                        // 30 steps a second, not every frame, since a resolve can sweep for minutes
                                        Timer {
                                            property int step: 0
                                            interval: 33
                                            repeat: true
                                            running: sweep.visible && taskProgress.visible && !Theme.reduceMotion
                                            onTriggered: {
                                                step = (step + 1) % 42
                                                const t = step / 42
                                                sweep.phase = t < 0.5 ? 2 * t * t : 1 - 2 * (1 - t) * (1 - t)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

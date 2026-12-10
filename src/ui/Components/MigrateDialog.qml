pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

AppPopup {
    id: dialog
    modal: true
    focus: true
    padding: Ui.sp(22)
    leftPadding: Ui.sp(Theme.look.dialog.side)
    closePolicy: Popup.CloseOnEscape

    parent: Overlay.overlay
    anchors.centerIn: Overlay.overlay
    dialog: true
    width: Math.min(Ui.sp(700), (parent?.width ?? Ui.sp(700)) - Ui.sp(56))
    height: Math.min(Ui.sp(720), (parent?.height ?? Ui.sp(720)) - Ui.sp(56))

    property string showLink: ""
    property string showTitle: ""
    property string showCover: ""
    property string currentProvider: ""
    property int    resumePrefill: 1
    property string searchedFor: ""
    property string searchedOn: ""

    // the store's entry, since the card's copy keeps the place number it was loaded with
    function openForLink(link) { openWith(App.library.entryForLink(link)) }

    function openWith(e) {
        if (!e.valid) return
        dialog.showLink = e.link
        dialog.showTitle = e.title || ""
        dialog.showCover = e.cover || ""
        dialog.currentProvider = e.provider || ""
        // the place's own episode number; a row position counts extras and an episode 0
        dialog.resumePrefill = e.placeNumber >= 1 ? Math.floor(e.placeNumber) : (e.lastWatchedIndex >= 0 ? e.lastWatchedIndex : 0) + 1
        resumeSpin.value = dialog.resumePrefill
        searchField.text = dialog.showTitle
        dialog.searchedFor = ""
        resultsView.currentIndex = -1
        App.migrateSearch.cancel()

        providerCombo.currentIndex = 0
        for (let i = 0; i < providerCombo.count; i++) {
            if (providerCombo.textAt(i) !== dialog.currentProvider) {
                providerCombo.currentIndex = i
                break
            }
        }
        dialog.open()
        dialog.runSearch()
    }

    function runSearch() {
        const q = searchField.text.trim()
        if (q.length === 0) return
        resultsView.currentIndex = -1
        dialog.searchedFor = q
        dialog.searchedOn = providerCombo.currentText
        App.searchOnProvider(providerCombo.currentText, q)
    }

    function step(delta) {
        const count = resultsView.count
        if (count <= 0 || App.migrateSearch.isLoading) return
        resultsView.currentIndex = Math.max(0, Math.min(count - 1, resultsView.currentIndex + delta))
        resultsView.positionViewAtIndex(resultsView.currentIndex, ListView.Contain)
    }

    function migrate() {
        if (resultsView.currentIndex < 0 || App.migrateSearch.isLoading) return
        App.migrateShow(dialog.showLink, resultsView.currentIndex, resumeSpin.value)
        dialog.close()
    }

    onOpened: searchField.forceActiveFocus()
    // Enter lets go of the field, so the results take the keys once they are in
    Connections {
        target: App.migrateSearch
        function onIsLoadingChanged() {
            if (dialog.opened && !App.migrateSearch.isLoading && !searchField.activeFocus && resultsView.count > 0)
                resultsView.forceActiveFocus()
        }
    }

    contentItem: ColumnLayout {
        spacing: Ui.sp(14)

        RowLayout {
            Layout.fillWidth: true
            spacing: Ui.sp(16)

            ShowItem {
                enabled: false
                Layout.preferredWidth: Ui.sp(62)
                Layout.preferredHeight: Math.round(Ui.sp(62) * aspectRatio)
                named: false
                showPlayAction: false
                showAddAction: false
                image.decodeWidth: Math.ceil(Ui.sp(62) * Screen.devicePixelRatio)
                showTitle: dialog.showTitle
                showCover: dialog.showCover
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Ui.sp(4)
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Migrate %1").arg(dialog.showTitle)
                    color: Theme.textPrimary
                    font.pixelSize: Ui.tp(Theme.headingSize)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    Accessible.role: Accessible.Heading
                    Accessible.name: text
                }
                Text {
                    Layout.fillWidth: true
                    visible: dialog.currentProvider !== ""
                    text: qsTr("Currently on %1 · pick the same show on another provider").arg(dialog.currentProvider)
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.metadataSize)
                    wrapMode: Text.Wrap
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Ui.sp(10)

            AppComboBox {
                id: providerCombo
                textRole: "text"
                model: App.providers
                currentIndex: 0
                onActivated: dialog.runSearch()
            }
            AppTextField {
                id: searchField
                placeholderText: qsTr("Search title")
                showClearButton: true
                Layout.fillWidth: true
                onAccepted: dialog.runSearch()
                Keys.onEscapePressed: dialog.close()
                Keys.onDownPressed: {
                    if (resultsView.count === 0 || App.migrateSearch.isLoading) return
                    resultsView.forceActiveFocus()
                    if (resultsView.currentIndex < 0) dialog.step(1)
                }
            }
            AppButton {
                text: qsTr("Search")
                onClicked: dialog.runSearch()
            }
        }

        Skinned { id: rule; Layout.fillWidth: true; Layout.preferredHeight: Ui.sp(8); part: "Rule"; control: rule }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: Ui.sp(96)

            ListView {
                id: resultsView
                anchors.fill: parent
                visible: !App.migrateSearch.isLoading
                model: App.migrateSearch
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: AppScrollBar {}
                currentIndex: -1
                activeFocusOnTab: count > 0

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Down) {
                        dialog.step(1)
                    } else if (event.key === Qt.Key_Up) {
                        if (resultsView.currentIndex <= 0) searchField.forceActiveFocus()
                        else dialog.step(-1)
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        dialog.migrate()
                    } else {
                        return
                    }
                    event.accepted = true
                }

                delegate: ShowRow {
                    id: row
                    required property int index
                    required property var model
                    width: ListView.view.width - Ui.sp(Theme.scrollbarGutter)
                    title: model.title
                    cover: model.cover
                    line: model.latestTxt
                    selected: ListView.isCurrentItem
                    keyed: selected && resultsView.activeFocus
                    last: index === ListView.view.count - 1
                    onClicked: mouse => { if (mouse.button === Qt.LeftButton) resultsView.currentIndex = row.index }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [title, line].filter(part => part !== "").join(", ")
                    Accessible.selected: selected
                    Accessible.onPressAction: resultsView.currentIndex = row.index
                    AppIcon {
                        opacity: row.selected ? 1 : 0
                        name: "check"
                        size: Ui.sp(18)
                        color: row.ink
                    }
                }
            }

            FocusRing { shown: resultsView.activeFocus && resultsView.currentIndex < 0; outset: 0; radius: 0 }

            AppSpinner {
                anchors.centerIn: parent
                visible: App.migrateSearch.isLoading
                running: visible
            }

            Text {
                anchors.centerIn: parent
                width: parent.width - Ui.sp(40)
                visible: !App.migrateSearch.isLoading && App.migrateSearch.count === 0
                text: App.migrateSearch.failure !== "" ? App.migrateSearch.failure
                    : App.migrateSearch.ran && dialog.searchedFor !== ""
                      ? qsTr("No results for “%1” on %2").arg(dialog.searchedFor).arg(dialog.searchedOn)
                    : qsTr("Search a provider to find the matching show.")
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.bodySize)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Ui.sp(Theme.look.dialog.gap)

            RowLayout {
                visible: resultsView.currentIndex >= 0
                spacing: Ui.sp(10)
                Text {
                    text: qsTr("Resume at episode")
                    color: Theme.textSecondary
                    font.pixelSize: Ui.tp(Theme.bodySize)
                }
                AppSpinBox {
                    id: resumeSpin
                    from: 1
                    to: 9999
                    value: dialog.resumePrefill
                }
            }

            Item { Layout.fillWidth: true }

            AppButton {
                text: qsTr("Cancel")
                secondary: true
                onClicked: dialog.close()
            }
            AppButton {
                Layout.rightMargin: Ui.sp(Theme.look.dialog.end)
                text: qsTr("Migrate")
                enabled: resultsView.currentIndex >= 0 && !App.migrateSearch.isLoading
                onClicked: dialog.migrate()
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    signal editorReleased()

    function refresh() {
        subQueryField.offerShowName()
        App.subtitleSearch.searchIfNew(subQueryField.text, App.playlist.subtitleHints())
    }
    function search() {
        App.subtitleSearch.search(subQueryField.text, App.playlist.subtitleHints())
    }

    ColumnLayout {
        anchors { fill: parent; bottomMargin: Ui.sp(14) }
        spacing: Ui.sp(8)

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            EpisodeField {
                id: subQueryField
                Layout.fillWidth: true
                placeholderText: qsTr("Search subtitles by title")
                onAccepted: root.search()
                onUnfocused: root.editorReleased()
            }

            AppButton {
                text: qsTr("Search")
                iconName: "search"
                wordless: root.width < Ui.sp(420)
                onClicked: root.search()
            }
        }

        Flow {
            id: subLangs
            Layout.fillWidth: true
            spacing: 6

            readonly property var codes: ["EN", "ES", "FR", "DE", "PT", "AR", "ZH", "JA", "KO"]
            readonly property var chosen: App.settings.subdlLanguages.split(",").filter(c => c !== "")
            readonly property var shown: codes.concat(chosen.filter(c => codes.indexOf(c) < 0))
            readonly property real share: Math.floor((width - spacing * (shown.length - 1)) / shown.length)

            function toggle(code) {
                let next = chosen.slice()
                const at = next.indexOf(code)
                if (at >= 0) next.splice(at, 1)
                else next.push(code)
                if (next.length === 0) return
                App.settings.subdlLanguages = next.join(",")
                languagesChosen.restart()
            }
            // several languages in a row are one search
            Timer { id: languagesChosen; interval: 800; onTriggered: root.search() }

            Repeater {
                model: subLangs.shown
                delegate: Chip {
                    id: langChip
                    required property string modelData
                    label: modelData
                    width: subLangs.share >= Ui.sp(34) ? Math.min(implicitWidth, subLangs.share) : implicitWidth
                    interactive: true
                    checkable: true
                    checked: subLangs.chosen.indexOf(modelData) >= 0
                    onClicked: subLangs.toggle(langChip.modelData)
                }
            }
        }

        RowLayout {
            id: outcome
            readonly property bool failed: App.subtitleSearch.error !== "" && !App.subtitleSearch.isLoading
            Layout.fillWidth: true
            Layout.preferredHeight: Ui.sp(42)
            spacing: Ui.sp(8)

            AppSpinner { visible: App.subtitleSearch.isLoading; running: visible; radius: Ui.sp(7) }
            Text {
                id: said
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Theme.onOverlayDim
                font.pixelSize: Ui.tp(Theme.metadataSize)
                text: App.subtitleSearch.isLoading ? qsTr("Searching…")
                    : outcome.failed ? App.subtitleSearch.error
                    : App.subtitleSearch.count > 0 ? qsTr("%L1 found").arg(App.subtitleSearch.count)
                    : App.subtitleSearch.query === "" ? qsTr("Search SubDL and Jimaku for subtitles.") : qsTr("No results")
                HoverHandler { id: saidHover }
                Loader {
                    active: saidHover.hovered && said.truncated
                    sourceComponent: AppToolTip { parent: said; text: said.text; visible: true }
                }
            }
            AppButton {
                // without a key a retry can only fail again
                readonly property bool noKey: App.settings.subdlApiKey === "" && App.settings.jimakuApiKey === ""
                visible: outcome.failed
                text: noKey ? qsTr("Settings") : qsTr("Retry")
                compact: true
                onClicked: noKey ? Ui.root.openSettings("audio", qsTr("Subtitle search")) : root.search()
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            PanelListView {
                anchors.fill: parent
                model: App.subtitleSearch

                delegate: ListRow {
                    id: subResult
                    required property string displayName
                    required property string release
                    required property string source
                    required property string language
                    required property string author
                    required property string episodeLabel
                    required property var    tags
                    required property bool   hearingImpaired
                    required property int    slot
                    required property bool   fetching
                    required property int    index

                    readonly property var chips: [episodeLabel, language].filter(chip => chip !== "")
                                                 .concat(Array.from(tags), hearingImpaired ? ["SDH"] : [])

                    width: ListView.view.width
                    implicitHeight: subRow.implicitHeight + 16
                    current: slot > 0
                    hovered: subHover.hovered
                    Accessible.role: Accessible.Button
                    Accessible.name: subResult.displayName
                    Accessible.description: subResult.release
                    Accessible.onPressAction: App.subtitleSearch.use(subResult.index)

                    RowLayout {
                        id: subRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                  leftMargin: Ui.sp(10); rightMargin: Ui.sp(10) }
                        spacing: 10

                        ColumnLayout {
                            spacing: 4

                            Text {
                                id: title
                                Layout.fillWidth: true
                                text: subResult.displayName
                                color: subResult.ink
                                font.pixelSize: Ui.tp(Theme.bodySize)
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                            Text {
                                id: releaseName
                                Layout.fillWidth: true
                                visible: text !== "" && text !== subResult.displayName
                                text: subResult.release
                                color: subResult.current ? subResult.ink : Theme.onOverlayDim
                                font.pixelSize: Ui.tp(Theme.captionSize)
                                elide: Text.ElideMiddle
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: subResult.chips
                                    delegate: Chip {
                                        required property string modelData
                                        label: modelData
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignRight
                                    text: [subResult.author, subResult.source].filter(part => part !== "").join(" · ")
                                    color: subResult.current ? subResult.ink : Theme.onOverlayDim
                                    font.pixelSize: Ui.tp(Theme.captionSize)
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        LineButtons {
                            id: subLines
                            // still there while it loads, or the row's text would wrap anew
                            opacity: subResult.fetching ? 0 : 1
                            enabled: !subResult.fetching
                            slot: subResult.slot
                            shown: Ui.mpv.subtitles.visible
                            name: subResult.displayName
                            onPicked: slot => App.subtitleSearch.use(subResult.index, slot)
                        }
                    }

                    AppSpinner {
                        visible: subResult.fetching
                        running: visible
                        radius: 6
                        x: subRow.x + subLines.x + (subLines.width - width) / 2
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    HoverHandler { id: subHover; cursorShape: Qt.PointingHandCursor }
                    // a double click is one choice
                    TapHandler { onSingleTapped: App.subtitleSearch.use(subResult.index) }
                    Loader {
                        active: subHover.hovered && !subLines.hovered && (title.truncated || releaseName.truncated)
                        sourceComponent: AppToolTip { parent: subResult; text: subResult.release || subResult.displayName; visible: true }
                    }
                }
            }
        }
    }
}

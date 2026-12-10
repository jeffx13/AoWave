pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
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
        anchors { fill: parent; margins: 10 }
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            AppTextField {
                id: subQueryField
                Layout.fillWidth: true
                placeholderText: qsTr("Search subtitles by title")
                showClearButton: true
                fontSize: Theme.compactSize
                onAccepted: root.search()
                onUnfocused: root.editorReleased()

                property string prefilled: ""
                function offerShowName() {
                    const hints = App.playlist.subtitleHints()
                    const pad = n => (n < 10 ? "0" : "") + n
                    const episode = hints.season > 0 && hints.episode > 0 ? "S" + pad(hints.season) + "E" + pad(hints.episode)
                                  : hints.episode > 0 ? "E" + pad(hints.episode) : ""
                    const edited = text !== "" && text !== prefilled
                    prefilled = !hints.show ? App.playlist.currentShowName() : episode ? hints.show + " " + episode : hints.show
                    text = !edited ? prefilled : episode ? text.replace(/\b(S\d+)?E\d+\s*$/i, episode) : text
                }
                Component.onCompleted: offerShowName()
            }

            AppButton {
                text: qsTr("Search")
                compact: true
                enabled: !App.subtitleSearch.isLoading
                onClicked: root.search()
            }
        }

        Flow {
            id: subLangs
            Layout.fillWidth: true
            spacing: 6

            readonly property var codes: ["EN", "ES", "FR", "DE", "PT", "AR", "ZH", "JA", "KO"]
            readonly property var chosen: App.settings.subdlLanguages.split(",").filter(c => c !== "")
            // the common languages keep their places as they toggle; another language searched comes last
            readonly property var shown: codes.concat(chosen.filter(c => codes.indexOf(c) < 0))

            function toggle(code) {
                let next = chosen.slice()
                const at = next.indexOf(code)
                if (at >= 0) next.splice(at, 1)
                else next.push(code)
                if (next.length === 0) return
                App.settings.subdlLanguages = next.join(",")
                if (!App.subtitleSearch.isLoading)
                    root.search()
            }

            Repeater {
                model: subLangs.shown
                delegate: Chip {
                    id: langChip
                    required property string modelData
                    label: modelData
                    filled: subLangs.chosen.indexOf(modelData) >= 0
                    // the last language on stays on, and looks it
                    enabled: !App.subtitleSearch.isLoading && !(filled && subLangs.chosen.length === 1)
                    opacity: enabled ? 1.0 : 0.5
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: subLangs.toggle(langChip.modelData) }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: App.subtitleSearch.error !== "" && !App.subtitleSearch.isLoading
            spacing: 8

            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.onOverlayDim
                font.pixelSize: Ui.sp(Theme.compactSize)
                text: App.subtitleSearch.error
            }
            AppButton {
                // without a key a retry can only fail again
                readonly property bool noKey: App.settings.subdlApiKey === ""
                text: noKey ? qsTr("Settings") : qsTr("Retry")
                compact: true
                focusPolicy: Qt.NoFocus
                onClicked: noKey ? Ui.root.openSettings("accounts", "SubDL") : root.search()
            }
        }

        Text {
            Layout.fillWidth: true
            visible: App.subtitleSearch.count === 0 && (App.subtitleSearch.isLoading || App.subtitleSearch.error === "")
            wrapMode: Text.Wrap
            color: Theme.onOverlayDim
            font.pixelSize: Ui.sp(Theme.compactSize)
            text: App.subtitleSearch.isLoading  ? qsTr("Searching…")
                : App.subtitleSearch.query === "" ? qsTr("Search SubDL for subtitles.")
                : qsTr("No results")
        }

        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 4
            model: App.subtitleSearch
            ScrollBar.vertical: AppScrollBar {}

            delegate: Rectangle {
                id: subResult
                required property string displayName
                required property string release
                required property string language
                required property string author
                required property string episodeLabel
                required property var    tags
                required property bool   hearingImpaired
                required property int    slot
                required property bool   fetching
                required property int    index

                readonly property var chips: {
                    let c = []
                    if (episodeLabel !== "") c.push(episodeLabel)
                    if (language !== "") c.push(language)
                    for (const t of tags) c.push(t)
                    if (hearingImpaired) c.push("SDH")
                    return c
                }

                width: ListView.view.width - Ui.sp(Theme.scrollbarGutter)
                implicitHeight: subCol.implicitHeight + 20
                radius: 10
                color: subResult.slot > 0 ? Qt.alpha(Theme.accent, 0.16)
                     : subHover.hovered   ? Theme.overlayFill
                                          : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.dur(120) } }

                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: 3
                    radius: 2
                    color: Theme.accent
                    visible: subResult.slot > 0
                }

                ColumnLayout {
                    id: subCol
                    anchors {
                        left: parent.left; right: parent.right; top: parent.top
                        leftMargin: 12; rightMargin: 12; topMargin: 10
                    }
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            text: subResult.displayName
                            color: Theme.onOverlay
                            font.pixelSize: Ui.sp(Theme.metadataSize)
                            font.bold: subResult.slot > 0
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: subResult.slot > 0
                            text: subResult.slot === 1 ? qsTr("Primary") : qsTr("Secondary")
                            color: Theme.onOverlayAccent
                            font.pixelSize: Ui.sp(Theme.captionSize)
                            font.bold: true
                        }

                        Chip {
                            id: secondChip
                            visible: subHover.hovered && subResult.slot !== 2
                            label: "2"
                            filled: subSecondHover.hovered
                            HoverHandler { id: subSecondHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: App.subtitleSearch.use(subResult.index, true) }
                            Loader {
                                active: subSecondHover.hovered
                                sourceComponent: AppToolTip { parent: secondChip; text: qsTr("Use as secondary subtitle"); visible: true }
                            }
                        }

                        AppSpinner {
                            visible: subResult.fetching
                            running: subResult.fetching
                            radius: 6
                        }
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
                            visible: subResult.author !== ""
                            text: subResult.author
                            color: Theme.onOverlayDim
                            font.pixelSize: Ui.sp(Theme.captionSize)
                            elide: Text.ElideRight
                        }
                    }
                }

                HoverHandler { id: subHover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    enabled: !subSecondHover.hovered
                    onTapped: App.subtitleSearch.use(subResult.index)
                }
            }
        }
    }
}

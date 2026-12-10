pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    readonly property bool finds: App.settings.aniskipEnabled
    readonly property int maxSeconds: 24 * 3600
    signal editorReleased()

    component Value: Text {
        height: Ui.sp(34)
        verticalAlignment: Text.AlignVCenter
        color: Theme.onOverlay
        font.pixelSize: Ui.tp(Theme.bodySize)
    }
    // m:ss, or h:mm:ss; a bare number reads as seconds
    component TimeBox: AppSpinBox {
        implicitHeight: Ui.sp(34)
        implicitWidth: Ui.sp(112)
        from: 0
        to: root.maxSeconds
        stepSize: 5
        focusPolicy: Qt.TabFocus
        textFromValue: (value, locale) => Ui.timeText(value)
        valueFromText: (text, locale) => text.split(":").reduce((total, part) => total * 60 + (parseInt(part, 10) || 0), 0)
        validator: RegularExpressionValidator { regularExpression: /[0-9:]*/ }
        onUnfocused: root.editorReleased()
    }
    component Flip: AppSwitch { anchors.verticalCenter: parent ? parent.verticalCenter : undefined }

    PanelCards {
        PanelCard {
            title: qsTr("Openings and endings")
            icon: "skip-forward"
            SettingRow {
                label: qsTr("Find openings and endings")
                sublabel: root.finds && App.skipTimes.status !== "" ? App.skipTimes.status : qsTr("Times from AniSkip")
                mark: !root.finds ? "transparent" : root.player.hasOP || root.player.hasED ? Theme.onOverlaySuccess : Theme.onOverlayDim
                Row {
                    spacing: Ui.sp(10)
                    AppSpinner {
                        anchors.verticalCenter: parent.verticalCenter
                        opacity: App.skipTimes.busy ? 1 : 0
                        running: App.skipTimes.busy
                        width: Ui.sp(18)
                        height: width
                        color: Theme.onOverlayAccent
                    }
                    Flip {
                        Accessible.name: qsTr("Find openings and endings")
                        checked: App.settings.aniskipEnabled
                        onToggled: App.settings.aniskipEnabled = checked
                    }
                }
            }
            SettingRow {
                enabled: root.finds
                label: qsTr("Skip them automatically")
                sublabel: qsTr("Off shows a Skip button")
                AppSwitch {
                    checked: App.settings.aniskipAuto && root.finds
                    onToggled: App.settings.aniskipAuto = checked
                }
            }
            SettingRow {
                enabled: root.finds && App.skipTimes.introRange !== ""
                label: qsTr("Opening")
                Value { text: App.skipTimes.introRange || "–" }
            }
            SettingRow {
                enabled: root.finds && App.skipTimes.outroRange !== ""
                label: qsTr("Ending")
                Value { text: App.skipTimes.outroRange || "–" }
            }
        }
        PanelCard {
            title: qsTr("Matched show")
            icon: "search"
            SettingRow {
                id: queryRow
                enabled: root.finds
                label: qsTr("Search title")
                Row {
                    spacing: Ui.sp(6)
                    AppTextField {
                        id: queryField
                        width: queryRow.width - again.width - parent.spacing
                        implicitHeight: Ui.sp(34)
                        Accessible.name: qsTr("Search title")
                        Component.onCompleted: text = App.skipTimes.searchQuery
                        onAccepted: App.skipTimes.searchQuery = text
                        onUnfocused: root.editorReleased()
                        Connections {
                            target: App.skipTimes
                            function onSearchQueryChanged() { if (!queryField.activeFocus) queryField.text = App.skipTimes.searchQuery }
                        }
                    }
                    IconButton {
                        id: again
                        iconName: "refresh-cw"
                        tip: qsTr("Search again")
                        // a new query searches by itself
                        onClicked: {
                            if (queryField.text !== App.skipTimes.searchQuery) App.skipTimes.searchQuery = queryField.text
                            else App.skipTimes.rematch()
                        }
                    }
                }
            }
            SettingRow {
                below: true
                label: qsTr("Found show")
                enabled: root.finds && App.skipTimes.showTitles.length > 0 && !App.skipTimes.busy
                AppComboBox {
                    height: Ui.sp(34)
                    placeholderText: qsTr("No match")
                    model: App.skipTimes.showTitles
                    currentIndex: App.skipTimes.selectedShowIndex
                    onActivated: App.skipTimes.selectedShowIndex = currentIndex
                }
            }
            SettingRow {
                enabled: root.finds && App.skipTimes.showTitles.length > 0 && App.skipTimes.selectedShowIndex >= 0
                label: qsTr("Episode")
                AppSpinBox {
                    implicitHeight: Ui.sp(34)
                    from: 1
                    to: Math.max(1, App.skipTimes.episodeCount, App.skipTimes.selectedEpisodeIndex)
                    value: App.skipTimes.selectedEpisodeIndex
                    focusPolicy: Qt.TabFocus
                    onValueModified: App.skipTimes.selectedEpisodeIndex = value
                    onUnfocused: root.editorReleased()
                }
            }
        }
        PanelCard {
            column: 1
            title: qsTr("Set by hand")
            icon: "sliders-horizontal"
            Text {
                Layout.fillWidth: true
                Layout.bottomMargin: Ui.sp(6)
                text: qsTr("Used when AniSkip has none; each show and folder keeps its own")
                color: Theme.onOverlayDim
                font.pixelSize: Ui.tp(Theme.captionSize)
                wrapMode: Text.Wrap
            }
            SettingRow {
                label: qsTr("Skip opening")
                AppSwitch {
                    checked: root.player.skipOP
                    onToggled: root.player.skipOP = checked
                }
            }
            SettingRow {
                label: qsTr("Start")
                TimeBox { value: root.player.skipOPStart; onValueModified: root.player.skipOPStart = value }
            }
            SettingRow {
                label: qsTr("Length")
                TimeBox { value: root.player.skipOPLength; onValueModified: root.player.skipOPLength = value }
            }
            AppButton {
                Layout.alignment: Qt.AlignRight
                compact: true
                secondary: true
                enabled: root.player.duration > 0
                text: qsTr("Opening starts now")
                onClicked: {
                    root.player.skipOPStart = Math.floor(root.player.time)
                    root.player.skipOP = true
                }
            }
            SettingRow {
                Layout.topMargin: Ui.sp(10)
                label: qsTr("Skip ending")
                AppSwitch {
                    checked: root.player.skipED
                    onToggled: root.player.skipED = checked
                }
            }
            SettingRow {
                label: qsTr("Length")
                TimeBox { value: root.player.skipEDLength; onValueModified: root.player.skipEDLength = value }
            }
            AppButton {
                Layout.alignment: Qt.AlignRight
                Layout.bottomMargin: Ui.sp(4)
                compact: true
                secondary: true
                enabled: root.player.duration > 0
                text: qsTr("Ending starts now")
                onClicked: {
                    root.player.skipEDLength = Math.max(0, Math.ceil(root.player.duration - root.player.time))
                    root.player.skipED = true
                }
            }
        }
    }
}

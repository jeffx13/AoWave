pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: root
    required property MpvPlayer player
    // the panel has another size or place than at first
    property bool moved: false
    signal usualRequested()

    PanelCards {
        PanelCard {
            title: qsTr("Playing")
            icon: "play-circle"
            PanelSlider {
                label: qsTr("Speed")
                from: 0.1; to: 4.0; stepSize: 0.05
                unitSuffix: "×"; decimals: 2
                // the keys go past the slider's end
                endText: root.player.speed > to ? root.player.speed.toFixed(2) + "×" : ""
                value: root.player.speed
                resetValue: 1
                onMoved: v => root.player.speed = v
            }
            SettingRow {
                label: qsTr("After the episode")
                PanelChoice {
                    parts: [{ key: "0", label: qsTr("Next") }, { key: "1", label: qsTr("Wait") }, { key: "2", label: qsTr("Stop") }]
                    current: String(App.settings.afterEpisode)
                    onPicked: key => App.settings.afterEpisode = Number(key)
                }
            }
            SettingRow {
                label: qsTr("Seek previews")
                AppSwitch {
                    checked: App.settings.seekPreviewsEnabled
                    onToggled: App.settings.seekPreviewsEnabled = checked
                }
            }
        }
        PanelCard {
            column: 1
            title: qsTr("This panel")
            icon: "layout-grid"
            PanelSlider {
                label: qsTr("Panel opacity")
                from: 50; to: 100; stepSize: 5
                unitSuffix: "%"
                value: App.settings.panelOpacity
                resetValue: 95
                onMoved: v => App.settings.panelOpacity = v
            }
            SettingRow {
                label: qsTr("Size and place")
                sublabel: qsTr("Pull its edges, or move it by its head")
                AppButton {
                    enabled: root.moved
                    compact: true
                    secondary: true
                    text: qsTr("Reset")
                    onClicked: root.usualRequested()
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player

    PanelScroll {
        SettingRow {
            label: qsTr("Seek previews")
            AppSwitch {
                anchors.verticalCenter: parent.verticalCenter
                checked: App.settings.seekPreviewsEnabled
                onToggled: App.settings.seekPreviewsEnabled = checked
            }
        }

        SettingRow {
            label: qsTr("Mute")
            AppSwitch {
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                checked: root.player.muted
                onToggled: root.player.muted = checked
            }
        }

        SettingRow {
            label: qsTr("Normalise volume")
            AppSwitch {
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                checked: App.settings.normalizeAudio
                onToggled: App.settings.normalizeAudio = checked
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.preferredHeight: 1
            color: Theme.overlayLine
        }

        PanelSlider {
            label: qsTr("Volume")
            from: 0; to: 200
            unitSuffix: "%"
            value: root.player.volume
            resetValue: 100
            onMoved: (v) => root.player.volume = v
        }

        PanelSlider {
            label: qsTr("Speed")
            from: 0.1; to: 4.0; stepSize: 0.05
            unitSuffix: "×"; decimals: 2
            value: root.player.speed
            resetValue: 1
            onMoved: (v) => root.player.speed = v
        }

        PanelSlider {
            label: qsTr("Panel opacity")
            from: 50; to: 100; stepSize: 5
            unitSuffix: "%"
            value: App.settings.panelOpacity
            resetValue: 95
            onMoved: (v) => App.settings.panelOpacity = v
        }
    }
}

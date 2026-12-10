pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player

    PanelCards {
        PanelCard {
            title: qsTr("Audio track")
            icon: "audio-lines"
            note: root.player.audioList.count > 1 ? root.player.audioList.count : ""
            ListView {
                id: tracks
                Layout.fillWidth: true
                Layout.preferredHeight: count > 0 ? contentHeight : Ui.sp(40)
                interactive: false
                currentIndex: -1
                model: root.player.audioList
                delegate: PickRow {
                    required property string name
                    required property int index
                    width: tracks.width
                    text: name
                    chosen: index === root.player.audioList.currentIndex
                    onClicked: root.player.setAudioIndex(index)
                }
                Text {
                    visible: tracks.count === 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("No audio tracks")
                    color: Theme.onOverlayDim
                    font.pixelSize: Ui.tp(Theme.bodySize)
                }
            }
        }
        PanelCard {
            column: 1
            title: qsTr("Sound")
            icon: "volume-2"
            PanelSlider {
                label: qsTr("Audio delay")
                from: -10; to: 10; stepSize: 0.05
                unitSuffix: " s"; decimals: 2
                value: root.player.audioDelay
                resetValue: 0
                onMoved: v => root.player.audioDelay = v
            }
            SettingRow {
                label: qsTr("Normalise volume")
                AppSwitch {
                    checked: App.settings.normalizeAudio
                    onToggled: App.settings.normalizeAudio = checked
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player

    PanelScroll {
        SettingRow {
            label: qsTr("Show danmaku")
            sublabel: qsTr("For this show")
            AppSwitch {
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                checked: root.player.danmakuShown
                onToggled: root.player.danmakuShown = checked
            }
        }

        PanelSlider {
            label: qsTr("Opacity")
            from: 10; to: 100; stepSize: 5
            unitSuffix: "%"
            commitOnRelease: true
            value: App.settings.danmakuOpacity
            resetValue: 80
            onMoved: (v) => App.settings.danmakuOpacity = v
        }

        PanelSlider {
            label: qsTr("Size")
            from: 50; to: 200; stepSize: 10
            unitSuffix: "%"
            commitOnRelease: true
            value: App.settings.danmakuFontScale
            resetValue: 100
            onMoved: (v) => App.settings.danmakuFontScale = v
        }

        SettingRow {
            label: qsTr("Scroll speed")
            DanmakuStepBox {
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                kind: "speed"
                value: App.settings.danmakuSpeed
                onPicked: step => App.settings.danmakuSpeed = step
            }
        }

        SettingRow {
            label: qsTr("Area")
            sublabel: qsTr("How much of the picture comments may cover")
            DanmakuStepBox {
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                kind: "area"
                value: App.settings.danmakuArea
                onPicked: step => App.settings.danmakuArea = step
            }
        }

        SettingRow {
            label: qsTr("Amount")
            sublabel: qsTr("Most comments on screen at once")
            DanmakuStepBox {
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                kind: "amount"
                value: App.settings.danmakuMaxOnScreen
                onPicked: step => App.settings.danmakuMaxOnScreen = step
            }
        }

        SettingRow {
            label: qsTr("Filter")
            sublabel: root.player.danmakuRated || !root.player.hasDanmaku ? qsTr("Hides low-rated comments")
                                                                         : qsTr("Only Bilibili rates comments")
            DanmakuStepBox {
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                kind: "filter"
                value: App.settings.danmakuMinWeight
                onPicked: step => App.settings.danmakuMinWeight = step
            }
        }

        AppButton {
            Layout.alignment: Qt.AlignRight
            Layout.rightMargin: 14
            Layout.topMargin: 4
            text: qsTr("More in Settings")
            secondary: true
            compact: true
            focusPolicy: Qt.NoFocus
            onClicked: Ui.root.openSettings("player", qsTr("Danmaku"))
        }
    }
}

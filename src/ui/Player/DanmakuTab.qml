pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    signal findRequested()

    component Steps: DanmakuStepBox { focusPolicy: Qt.TabFocus; implicitHeight: Ui.sp(34) }

    PanelCards {
        PanelCard {
            column: 2
            title: root.player.hasDanmaku ? qsTr("%L1 shown").arg(root.player.danmakuDrawn) : qsTr("No danmaku")
            brief: root.player.hasDanmaku ? "%L1".arg(root.player.danmakuDrawn) : ""
            icon: "danmaku"
            note: root.player.hasDanmaku ? qsTr("of %L1").arg(root.player.danmakuTotal) + "\u009C/ %L1".arg(root.player.danmakuTotal) : ""
            tools: AppButton {
                compact: true
                secondary: true
                iconName: "search"
                text: qsTr("Add a site")
                onClicked: root.findRequested()
            }
            DanmakuShares {
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(4)
                Layout.bottomMargin: Ui.sp(4)
                counts: root.player.danmakuCounts
                total: root.player.danmakuTotal
            }
        }
        PanelCard {
            title: qsTr("How many")
            icon: "sliders-horizontal"
            PanelSlider {
                label: qsTr("At once")
                sublabel: root.player.danmakuLiked.length > 0 ? qsTr("The best liked come first") : ""
                from: 1; to: App.settings.danmakuRoom; stepSize: 1
                endText: qsTr("All that fit")
                commitOnRelease: true
                value: App.settings.danmakuAtOnce > 0 ? Math.min(App.settings.danmakuAtOnce, to) : to
                onMoved: v => App.settings.danmakuAtOnce = v >= to ? 0 : v
            }
            Repeater {
                model: root.player.danmakuLiked
                SettingRow {
                    id: likes
                    required property int modelData
                    label: qsTr("Likes")
                    sublabel: qsTr("%1 counts them").arg(Ui.danmakuSites[modelData])
                    Steps {
                        kind: "likes"
                        value: App.settings.danmakuLikes[likes.modelData]
                        onPicked: step => App.settings.setDanmakuLikes(likes.modelData, step)
                    }
                }
            }
            SettingRow {
                visible: root.player.danmakuLiked.includes(1)
                label: qsTr("Bilibili's level")
                sublabel: qsTr("Its own rating, up to 11")
                Steps {
                    kind: "level"
                    value: App.settings.danmakuMinWeight
                    onPicked: step => App.settings.danmakuMinWeight = step
                }
            }
            AppButton {
                Layout.alignment: Qt.AlignRight
                Layout.topMargin: Ui.sp(6)
                Layout.bottomMargin: Ui.sp(4)
                text: qsTr("More in Settings")
                iconName: "settings"
                secondary: true
                compact: true
                onClicked: Ui.root.openSettings("danmaku")
            }
        }
        PanelCard {
            column: 1
            title: qsTr("Look")
            icon: "eye"
            PanelSlider {
                label: qsTr("Opacity")
                from: 10; to: 100; stepSize: 5
                unitSuffix: "%"
                commitOnRelease: true
                value: App.settings.danmakuOpacity
                resetValue: 80
                onMoved: v => App.settings.danmakuOpacity = v
            }
            PanelSlider {
                label: qsTr("Size")
                from: 50; to: 200; stepSize: 10
                unitSuffix: "%"
                commitOnRelease: true
                value: App.settings.danmakuFontScale
                resetValue: 100
                onMoved: v => App.settings.danmakuFontScale = v
            }
            SettingRow {
                label: qsTr("Scroll speed")
                Steps {
                    kind: "speed"
                    value: App.settings.danmakuSpeed
                    onPicked: step => App.settings.danmakuSpeed = step
                }
            }
            SettingRow {
                label: qsTr("Area")
                Steps {
                    kind: "area"
                    value: App.settings.danmakuArea
                    onPicked: step => App.settings.danmakuArea = step
                }
            }
        }
    }
}

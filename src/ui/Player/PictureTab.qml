pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    property string page
    readonly property var picture: App.settings.picture
    readonly property var frame: player.frame

    function set(values) { App.settings.picture = values }
    function place(values) { root.player.setFrame(values) }

    Loader {
        anchors.fill: parent
        sourceComponent: root.page === "frame" ? framePage : lookPage
    }

    Component {
        id: lookPage
        Item {
            PanelCards {
                PanelCard {
                    column: 2
                    title: qsTr("Fix a problem")
                    icon: "magic"
                    PictureFixes {
                        PictureFix {
                            text: qsTr("Too dark")
                            iconName: "brightness"
                            line: qsTr("Lifts the shadows")
                            tip: qsTr("Dark scenes get lighter and black stays black. For every show.")
                            on: root.picture.tooDark
                            onClicked: root.set({ tooDark: !on })
                        }
                        PictureFix {
                            text: qsTr("Stripes")
                            iconName: "stripes"
                            line: qsTr("Smooths them out")
                            tip: qsTr("Removes the steps in skies and shadows, common in anime. For every show.")
                            on: root.picture.deband
                            onClicked: root.set({ deband: !on })
                        }
                        PictureFix {
                            text: qsTr("Washed out")
                            iconName: "contrast"
                            line: qsTr("Makes grey black")
                            tip: qsTr("For a washed-out picture, with grey where black should be. For this show.")
                            on: root.frame.greyBlacks
                            onClicked: root.place({ greyBlacks: !on })
                        }
                        PictureFix {
                            text: qsTr("Black bars")
                            iconName: "frame"
                            line: !on ? qsTr("Cuts them off") : root.frame.barsFound === "cut" ? qsTr("Cut off")
                                  : root.frame.barsFound === "none" ? qsTr("None found") : qsTr("Looking for them…")
                            tip: qsTr("Finds bars that are part of the video and cuts them off. For this show.")
                            on: root.frame.bars
                            onClicked: root.place({ bars: !on })
                        }
                    }
                }
                PanelCard {
                    title: qsTr("Sharpness")
                    icon: "sparkles"
                    SettingRow {
                        id: upscalerRow
                        readonly property var options: root.player.upscalers
                        readonly property bool on: root.picture.upscaler !== options[0]?.id
                        readonly property bool nvidia: root.picture.upscaler === "vsr" && options.some(option => option.id === "vsr" && option.nvidia)
                        label: qsTr("Upscaler")
                        sublabel: on && root.player.upscalerState !== "" ? root.player.upscalerState
                                  : nvidia ? qsTr("Turn on Super Resolution in the NVIDIA App; its quality setting applies.")
                                           : qsTr("Sharpens a video that is smaller than the screen")
                        mark: !on || root.player.upscalerState === "" ? "transparent"
                              : root.player.upscalerWorks ? Theme.onOverlaySuccess : Theme.onOverlayDim
                        PanelChoice {
                            parts: upscalerRow.options.map(option => ({ key: option.id, label: option.name }))
                            current: root.picture.upscaler
                            onPicked: key => root.player.pickUpscaler(key)
                        }
                    }
                    SettingRow {
                        label: qsTr("Smooth motion")
                        sublabel: qsTr("Even movement where the video's frame rate does not suit the screen")
                        AppSwitch {
                            checked: App.settings.smoothMotion
                            onToggled: App.settings.smoothMotion = checked
                        }
                    }
                }
                PanelCard {
                    id: byHand
                    readonly property var colours: [
                        { key: "brightness", label: qsTr("Brightness"), most: 50 },
                        { key: "contrast", label: qsTr("Contrast"), most: 50 },
                        { key: "saturation", label: qsTr("Saturation"), most: 100 },
                        { key: "gamma", label: qsTr("Gamma"), most: 50 }
                    ]
                    column: 1
                    title: qsTr("By hand")
                    icon: "sliders-horizontal"
                    tools: AppButton {
                        enabled: byHand.colours.some(colour => root.picture[colour.key] !== 0)
                        compact: true
                        secondary: true
                        text: qsTr("Reset")
                        onClicked: root.set({ brightness: 0, contrast: 0, saturation: 0, gamma: 0 })
                    }
                    Repeater {
                        model: byHand.colours
                        PanelSlider {
                            required property var modelData
                            label: modelData.label
                            from: -modelData.most
                            to: modelData.most
                            stepSize: 1
                            value: root.picture[modelData.key]
                            onMoved: v => root.set({ [modelData.key]: v })
                        }
                    }
                }
            }
        }
    }

    Component {
        id: framePage
        Item {
            id: shape
            // stretched over the player, a picture has neither a shape nor a size of its own
            readonly property bool stretched: root.frame.fit === "stretch"
            PanelCards {
                PanelCard {
                    title: qsTr("Shape")
                    icon: "frame"
                    SettingRow {
                        label: qsTr("Fit")
                        sublabel: root.frame.fit === "fill" ? qsTr("No black bars, but the edges are cut")
                                  : root.frame.fit === "stretch" ? qsTr("No black bars, but out of shape") : qsTr("All of it, with black bars where needed")
                        PanelChoice {
                            parts: [{ key: "whole", label: qsTr("Whole") }, { key: "fill", label: qsTr("Fill") }, { key: "stretch", label: qsTr("Stretch") }]
                            current: root.frame.fit
                            onPicked: key => root.place({ fit: key })
                        }
                    }
                    SettingRow {
                        enabled: !shape.stretched
                        label: qsTr("Aspect ratio")
                        sublabel: shape.stretched ? qsTr("Not while Fit is Stretch") : qsTr("For a video that looks squeezed")
                        PanelChoice {
                            parts: [{ key: "", label: qsTr("Auto") }, { key: "16:9", label: "16:9" }, { key: "4:3", label: "4:3" }, { key: "21:9", label: "21:9" }]
                            current: root.frame.aspect
                            onPicked: key => root.place({ aspect: key })
                        }
                    }
                    PanelSlider {
                        enabled: !shape.stretched
                        label: qsTr("Zoom")
                        from: 100; to: 200; stepSize: 5
                        unitSuffix: "%"
                        value: root.frame.zoom
                        resetValue: 100
                        onMoved: v => root.place({ zoom: v })
                    }
                }
                PanelCard {
                    column: 1
                    title: qsTr("Turn and mend")
                    icon: "rotate-ccw"
                    SettingRow {
                        label: qsTr("Rotate")
                        PanelChoice {
                            parts: [0, 90, 180, 270].map(turn => ({ key: String(turn), label: turn + "°" }))
                            current: String(root.frame.rotate)
                            onPicked: key => root.place({ rotate: Number(key) })
                        }
                    }
                    SettingRow {
                        label: qsTr("Deinterlace")
                        sublabel: qsTr("For comb-like edges in old TV recordings")
                        AppSwitch {
                            checked: root.frame.deinterlace
                            onToggled: root.place({ deinterlace: checked })
                        }
                    }
                    RowLayout {
                        Layout.topMargin: Ui.sp(6)
                        Layout.bottomMargin: Ui.sp(4)
                        spacing: Ui.sp(8)
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Kept for this show")
                            wrapMode: Text.Wrap
                            color: Theme.onOverlayDim
                            font.pixelSize: Ui.tp(Theme.captionSize)
                        }
                        AppButton {
                            compact: true
                            secondary: true
                            enabled: root.frame.fit !== "whole" || root.frame.aspect !== "" || root.frame.zoom !== 100 || root.frame.rotate !== 0 || root.frame.deinterlace
                            text: qsTr("Reset all of these")
                            onClicked: root.place({ fit: "whole", aspect: "", zoom: 100, rotate: 0, deinterlace: false })
                        }
                    }
                }
            }
        }
    }
}

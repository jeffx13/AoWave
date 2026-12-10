pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: root
    // common families first, then every installed one; a saved family that is gone stays listed
    readonly property var fonts: {
        const installed = Qt.fontFamilies()
        const common = ["Segoe UI", "Arial", "Verdana", "Tahoma", "Trebuchet MS", "Georgia",
                        "Microsoft YaHei", "Yu Gothic", "Malgun Gothic"].filter(family => installed.includes(family))
        const list = [""].concat(common, installed.filter(family => !common.includes(family)))
        const saved = App.settings.subFont
        return saved === "" || list.includes(saved) ? list : list.concat(saved)
    }
    readonly property var colors: [
        { hex: "#FFFFFF", name: qsTr("White") }, { hex: "#FFE45C", name: qsTr("Yellow") },
        { hex: "#8FE3FF", name: qsTr("Blue") }, { hex: "#A8F08A", name: qsTr("Green") },
        { hex: "#FFB8D9", name: qsTr("Pink") }
    ]
    readonly property var secondColors: [{ hex: "#FFE08A", name: qsTr("Pale yellow") }].concat(colors)

    component Swatches: Row {
        id: swatches
        required property var colors
        required property string current
        signal picked(string hex)
        readonly property int at: colors.findIndex(one => one.hex === current.toUpperCase())
        function step(by) {
            const next = Math.max(0, Math.min(colors.length - 1, at + by))
            if (next !== at) picked(colors[next].hex)
        }
        spacing: Ui.sp(8)
        activeFocusOnTab: true
        Keys.onLeftPressed: step(-1)
        Keys.onRightPressed: step(1)
        Accessible.role: Accessible.Grouping
        readonly property string rowLabel: Ui.labelOf(swatches)
        readonly property string chosenName: at >= 0 ? colors[at].name : ""
        Accessible.name: rowLabel || chosenName
        Accessible.description: rowLabel ? chosenName : ""
        Repeater {
            model: swatches.colors
            // a ring apart from the colour, or it would be lost on one like itself
            delegate: Rectangle {
                id: swatch
                required property int index
                required property var modelData
                readonly property bool on: swatches.current.toUpperCase() === modelData.hex
                width: Ui.sp(26)
                height: width
                radius: width / 2
                color: "transparent"
                border { width: on ? Ui.sp(2) : 0; color: Theme.onOverlay }
                FocusRing { shown: swatches.activeFocus && (swatch.on || swatches.at < 0 && swatch.index === 0) }
                Rectangle {
                    anchors { fill: parent; margins: swatch.on ? Ui.sp(5) : 1 }
                    radius: width / 2
                    color: swatch.modelData.hex
                }
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData.name
                Accessible.checked: on
                Accessible.onPressAction: swatches.picked(modelData.hex)
                Place.pointer: Qt.PointingHandCursor
                TapHandler { onTapped: swatches.picked(swatch.modelData.hex) }
            }
        }
    }

    // literal colours stand in for a video frame
    Rectangle {
        id: screen
        width: parent.width
        height: Math.max(Ui.sp(104), preview.implicitHeight + Ui.sp(24))
        clip: true
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#3a4a6b" }
            GradientStop { position: 1.0; color: "#121826" }
        }
        SubtitleLayer {
            id: preview
            // the other line is one of the languages the app itself speaks
            readonly property string english: "I will be back before the festival ends."
            readonly property string said: qsTr("I will be back before the festival ends.")
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            height: implicitHeight
            sample: [said, said === english ? "祭りが終わる前に帰ってくるよ。" : english]
            sampleUnit: Ui.sp(60) / 100
        }
    }

    Item {
        anchors { fill: parent; topMargin: screen.height + Ui.sp(12) }
        PanelCards {
            PanelCard {
                title: qsTr("Text")
                icon: "captions"
                PanelSlider {
                    label: qsTr("Size")
                    from: 50; to: 200; stepSize: 5
                    unitSuffix: "%"
                    // 40 is 100%, so a step of 5% is 2
                    value: App.settings.subFontSize * 2.5
                    resetValue: 100
                    onMoved: v => App.settings.subFontSize = Math.round(v / 5) * 2
                }
                SettingRow {
                    label: qsTr("Font")
                    PanelChoice {
                        parts: root.fonts.map(family => ({ key: family, label: family === "" ? qsTr("Default") : family }))
                        previewFont: index => root.fonts[index]
                        current: App.settings.subFont
                        onPicked: family => App.settings.subFont = family
                    }
                }
                SettingRow {
                    label: qsTr("Colour")
                    Swatches {
                        colors: root.colors
                        current: App.settings.subColor
                        onPicked: hex => App.settings.subColor = hex
                    }
                }
                SettingRow {
                    label: qsTr("Bold")
                    AppSwitch {
                        checked: App.settings.subBold
                        onToggled: App.settings.subBold = checked
                    }
                }
            }
            PanelCard {
                column: 1
                title: qsTr("Second subtitle")
                icon: "layers"
                PanelSlider {
                    label: qsTr("Size")
                    sublabel: qsTr("Of the first one's")
                    from: 40; to: 100; stepSize: 5
                    unitSuffix: "%"
                    value: App.settings.subSecondSize
                    resetValue: 75
                    onMoved: v => App.settings.subSecondSize = v
                }
                SettingRow {
                    label: qsTr("Colour")
                    Swatches {
                        colors: root.secondColors
                        current: App.settings.subSecondColor
                        onPicked: hex => App.settings.subSecondColor = hex
                    }
                }
            }
            PanelCard {
                column: 1
                title: qsTr("Place")
                icon: "arrow-down-to-line"
                PanelSlider {
                    label: qsTr("Position")
                    sublabel: qsTr("100% is the very bottom")
                    from: 0; to: 100; stepSize: 1
                    unitSuffix: "%"
                    value: App.settings.subPos
                    resetValue: 100
                    onMoved: v => App.settings.subPos = v
                }
                SettingRow {
                    label: qsTr("Restyle styled subtitles")
                    sublabel: qsTr("Overrides built-in subtitle styles, common in fansubs") + "\n" + qsTr("Signs placed by styled subtitles keep their own size.")
                    AppSwitch {
                        checked: App.settings.subOverrideStyled
                        onToggled: App.settings.subOverrideStyled = checked
                    }
                }
            }
            PanelCard {
                title: qsTr("Edge and background")
                icon: "contrast"
                PanelSlider {
                    label: qsTr("Outline")
                    from: 0; to: 6; stepSize: 0.2
                    decimals: 1
                    value: App.settings.subOutline
                    onMoved: v => App.settings.subOutline = v
                }
                PanelSlider {
                    label: qsTr("Shadow")
                    from: 0; to: 6; stepSize: 0.2
                    decimals: 1
                    value: App.settings.subShadow
                    onMoved: v => App.settings.subShadow = v
                }
                PanelSlider {
                    label: qsTr("Background box")
                    from: 0; to: 100; stepSize: 5
                    unitSuffix: "%"
                    value: App.settings.subBackground
                    onMoved: v => App.settings.subBackground = v
                }
            }
        }
    }
}

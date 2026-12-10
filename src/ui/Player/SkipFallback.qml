pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

ColumnLayout {
    id: root
    required property MpvPlayer player
    readonly property int maxSeconds: 24 * 3600
    signal editorReleased()
    spacing: 8

    component SkipCard: Rectangle {
        id: skipCard
        property string label
        property bool   active
        default property alias content: extraSlot.data

        signal cardToggled()

        Layout.fillWidth: true
        implicitHeight: skipContent.implicitHeight + 20
        radius: 12
        color: Theme.overlayFillSoft
        border.color: skipCard.active ? Theme.accent : Theme.overlayFill
        border.width: 1
        Behavior on border.color { ColorAnimation { duration: Theme.dur(150) } }

        ColumnLayout {
            id: skipContent
            anchors {
                fill: parent
                margins: 10
            }
            spacing: 8

            RowLayout {
                spacing: 8
                Text {
                    text: skipCard.label
                    color: Theme.onOverlayMuted
                    font.pixelSize: Ui.sp(Theme.bodySize)
                    Layout.fillWidth: true
                }
                AppCheckBox {
                    focusPolicy: Qt.NoFocus
                    checked: skipCard.active
                    onToggled: skipCard.cardToggled()
                }
            }

            Item {
                id: extraSlot
                Layout.fillWidth: true
                implicitHeight: childrenRect.height
            }
        }
    }

    // m:ss, or h:mm:ss; a bare number reads as seconds
    component TimeBox: AppSpinBox {
        Layout.fillWidth: true
        from: 0
        to: root.maxSeconds
        stepSize: 5
        focusPolicy: Qt.NoFocus
        textFromValue: (value, locale) => Ui.timeText(value)
        valueFromText: (text, locale) => text.split(":").reduce((total, part) => total * 60 + (parseInt(part, 10) || 0), 0)
        validator: RegularExpressionValidator { regularExpression: /[0-9:]*/ }
        onUnfocused: root.editorReleased()
    }

    component FieldLabel: Text {
        color: Theme.onOverlayDim
        font.pixelSize: Ui.sp(Theme.bodySize)
    }

    SkipCard {
        label: qsTr("Skip opening")
        active: root.player.skipOP
        onCardToggled: root.player.skipOP = !root.player.skipOP

        ColumnLayout {
            width: parent.width
            spacing: 8
            RowLayout {
                spacing: 8
                FieldLabel { text: qsTr("Start") }
                TimeBox {
                    value: root.player.skipOPStart
                    onValueModified: root.player.skipOPStart = value
                }
                FieldLabel { text: qsTr("Length") }
                TimeBox {
                    value: root.player.skipOPLength
                    onValueModified: root.player.skipOPLength = value
                }
            }
            AppButton {
                compact: true
                enabled: root.player.duration > 0
                text: qsTr("Opening starts now")
                onClicked: {
                    root.player.skipOPStart = Math.floor(root.player.time)
                    root.player.skipOP = true
                }
            }
        }
    }

    SkipCard {
        label: qsTr("Skip ending")
        active: root.player.skipED
        onCardToggled: root.player.skipED = !root.player.skipED

        ColumnLayout {
            width: parent.width
            spacing: 8
            RowLayout {
                spacing: 8
                FieldLabel { text: qsTr("Length") }
                TimeBox {
                    value: root.player.skipEDLength
                    onValueModified: root.player.skipEDLength = value
                }
            }
            AppButton {
                compact: true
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

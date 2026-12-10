pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AppTextField {
    id: dateField

    property string date: ""
    signal edited(string value)

    function isoOf(year, month, day) {
        const pad = n => (n < 10 ? "0" : "") + n
        return year + "-" + pad(month + 1) + "-" + pad(day)
    }

    readonly property bool valid: {
        if (text === "") return true
        const parts = /^(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?$/.exec(text)
        if (!parts) return false
        const month = parts[2] === undefined ? 1 : Number(parts[2])
        const day = parts[3] === undefined ? 1 : Number(parts[3])
        const at = new Date(Number(parts[1]), month - 1, day)
        return at.getMonth() === month - 1 && at.getDate() === day
    }

    text: date
    placeholderText: "YYYY-MM-DD"
    color: valid || (activeFocus && text.length < 10) ? Theme.textPrimary : Theme.textDanger
    validator: RegularExpressionValidator { regularExpression: /^\d{0,4}(-\d{0,2}(-\d{0,2})?)?$/ }
    onTextEdited: if (valid) edited(text)
    onActiveFocusChanged: {
        if (activeFocus) return
        // Escape reaches it only through the field
        calendar.kept?.close()
        if (!valid) text = Qt.binding(() => dateField.date)
    }
    trailingIcon: "calendar"
    trailingTip: qsTr("Pick a day")
    onTrailingClicked: calendar.made().toggle()
    Keys.onEscapePressed: event => {
        event.accepted = calendar.up
        calendar.kept?.close()
    }

    Later {
        id: calendar
        AppPopup {
            id: picker
            // the month on show, 0 being January
            property int year: 0
            property int month: 0
            function shift(by) {
                const at = new Date(year, month + by, 1)
                year = at.getFullYear()
                month = at.getMonth()
            }

            toggledByParent: true
            parent: dateField
            y: dateField.height + Ui.sp(6) + Ui.hang
            margins: 12
            padding: 10
            onAboutToShow: {
                // the field takes the keys, as it closes the picker on Escape
                dateField.forceActiveFocus()
                const parts = /^(\d{4})(?:-(\d{2}))?/.exec(dateField.text)
                const today = new Date()
                year = parts ? Number(parts[1]) : today.getFullYear()
                month = parts && parts[2] ? Math.max(0, Math.min(11, Number(parts[2]) - 1)) : parts ? 0 : today.getMonth()
            }

            // loaded only while open, as day cells in every closed field delay the first frame
            contentItem: Loader {
                active: picker.visible
                sourceComponent: ColumnLayout {
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true
                        IconButton {
                            size: "small"
                            iconName: "chevron-left"
                            tip: qsTr("Previous month")
                            onClicked: picker.shift(-1)
                        }
                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: Ui.dateText(new Date(picker.year, picker.month, 1), "month")
                            color: Theme.textPrimary
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                        IconButton {
                            size: "small"
                            iconName: "chevron-right"
                            tip: qsTr("Next month")
                            onClicked: picker.shift(1)
                        }
                    }
                    DayOfWeekRow {
                        Layout.fillWidth: true
                        locale: grid.locale
                        delegate: Text {
                            required property string shortName
                            text: shortName
                            horizontalAlignment: Text.AlignHCenter
                            color: Theme.textMuted
                            font.pixelSize: Ui.tp(Theme.captionSize)
                        }
                    }
                    MonthGrid {
                        id: grid
                        Layout.fillWidth: true
                        year: picker.year
                        month: picker.month
                        locale: Qt.locale()
                        spacing: 2
                        // the day roles, not the date, which is midnight UTC and a day early west of it
                        delegate: Rectangle {
                            id: dayCell
                            required property int year
                            required property int month
                            required property int day
                            required property bool today
                            readonly property string iso: dateField.isoOf(year, month, day)
                            readonly property bool chosen: iso === dateField.text
                            function pick() {
                                dateField.edited(iso)
                                picker.close()
                            }

                            implicitWidth: Ui.sp(32)
                            implicitHeight: Ui.sp(28)
                            radius: 8
                            color: chosen ? Theme.accent : dayHover.hovered ? Theme.hoverFill : "transparent"
                            border.width: today && !chosen ? 1 : 0
                            border.color: Theme.accent
                            Accessible.role: Accessible.Button
                            Accessible.name: new Date(year, month, day).toLocaleDateString(Qt.locale(), Locale.LongFormat)
                            Accessible.onPressAction: pick()

                            Text {
                                anchors.centerIn: parent
                                text: dayCell.day
                                color: dayCell.chosen ? Theme.accentInk : dayCell.month === grid.month ? Theme.textPrimary : Theme.textMuted
                                font.pixelSize: Ui.tp(Theme.metadataSize)
                                font.features: { "tnum": 1 }
                            }
                            HoverHandler { id: dayHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: dayCell.pick() }
                        }
                    }
                }
            }
        }
    }
}

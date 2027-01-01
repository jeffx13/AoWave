pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

GridLayout {
    columns: width > Ui.sp(640) ? 2 : 1
    columnSpacing: Ui.sp(36)
    rowSpacing: Ui.sp(20)
    uniformCellWidths: true

    Repeater {
        model: Array.from(Theme.all).filter(look => look.secrets.length > 0)
        delegate: ColumnLayout {
            id: chapter
            required property Measures modelData
            readonly property int found: modelData.secrets.filter(one => Secrets.found[one.id]).length
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Ui.sp(7)
            Text {
                text: chapter.modelData.label + "  " + qsTr("%1 of %2").arg(chapter.found).arg(chapter.modelData.secrets.length)
                color: Theme.textPrimary
                font.pixelSize: Ui.tp(Theme.nameSize)
            }
            Repeater {
                model: chapter.modelData.secrets
                delegate: RowLayout {
                    id: line
                    required property var modelData
                    readonly property var at: Secrets.found[modelData.id]
                    readonly property bool calls: modelData.calls === true || modelData.again === true && !!at
                    Layout.fillWidth: true
                    spacing: Ui.sp(9)
                    AppIcon {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: Ui.sp(2)
                        name: line.at ? "sparkles" : "eye-off"
                        size: Ui.sp(15)
                        color: line.at ? Theme.pal.gold : Theme.textDisabled
                    }
                    Text {
                        Layout.fillWidth: true
                        text: line.at || line.calls ? line.modelData.name : line.modelData.riddle
                        wrapMode: Text.Wrap
                        color: line.at ? Theme.textPrimary : Theme.textMuted
                        font.pixelSize: Ui.tp(Theme.bodySize)
                    }
                    // no taller than a line, so rows with and without it stand alike
                    Item {
                        visible: play.active
                        Layout.alignment: Qt.AlignTop
                        implicitWidth: play.width
                        implicitHeight: Ui.tp(Theme.bodySize)
                        Loader {
                            id: play
                            anchors.verticalCenter: parent.verticalCenter
                            active: line.calls && chapter.modelData.name === Theme.look.name
                            sourceComponent: AppButton {
                                flat: true
                                compact: true
                                iconName: "play"
                                text: qsTr("Play")
                                onClicked: Secrets.call(line.modelData.id)
                            }
                        }
                    }
                    Text {
                        visible: !!line.at
                        Layout.alignment: Qt.AlignTop
                        text: line.at ? Ui.airDay(line.at) : ""
                        color: Theme.textMuted
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                }
            }
        }
    }
}

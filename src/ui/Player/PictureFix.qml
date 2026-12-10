pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

AppButton {
    id: fix
    property string line: ""
    // for its name in one line
    readonly property real needs: Math.ceil(named.implicitWidth) + sign.width + words.spacing + leftPadding + rightPadding

    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.minimumWidth: 0
    Layout.fillHeight: true
    implicitHeight: Math.max(Ui.sp(line !== "" ? 56 : 38), words.implicitHeight + Ui.sp(line !== "" ? 6 : 12))
    leftPadding: Ui.sp(line !== "" ? 10 : 7)
    secondary: true
    Accessible.role: Accessible.CheckBox
    Accessible.name: text
    Accessible.description: tip
    Accessible.checkable: true
    Accessible.checked: on

    contentItem: RowLayout {
        id: words
        scale: fix.pressScale
        readonly property int stands: fix.line !== "" ? Qt.AlignTop : Qt.AlignVCenter
        spacing: Ui.sp(fix.line !== "" ? 8 : 6)
        AppIcon {
            id: sign
            Layout.alignment: words.stands
            Layout.topMargin: fix.line !== "" ? Ui.sp(6) + Math.max(0, (named.height - height) / 2) : 0
            name: fix.iconName
            filled: fix.on
            size: Ui.sp(17)
            color: fix.inkColor
        }
        ColumnLayout {
            Layout.alignment: words.stands
            Layout.topMargin: fix.line !== "" ? Ui.sp(6) : 0
            spacing: 0
            Text {
                id: named
                Layout.fillWidth: true
                text: fix.text
                elide: Text.ElideRight
                color: fix.inkColor
                font.pixelSize: Ui.tp(Theme.bodySize)
            }
            Text {
                visible: text !== ""
                Layout.fillWidth: true
                text: fix.line
                wrapMode: Text.Wrap
                color: fix.inkColor
                opacity: 0.8
                font.pixelSize: Ui.tp(Theme.captionSize)
            }
        }
    }
}

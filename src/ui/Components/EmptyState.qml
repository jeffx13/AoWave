pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root

    // library, history, downloads, player or found (a search found nothing)
    property string scene: ""
    property string icon: ""
    property string title: ""
    property string hint: ""
    property string actionText: ""
    property string actionIcon: ""
    property string otherText: ""
    property string otherIcon: ""
    property string actionTip: ""
    property string otherTip: ""
    property color titleColor: Theme.textSecondary
    property color hintColor: Theme.textMuted
    signal actionTriggered()
    signal otherTriggered()

    readonly property bool painted: scene !== ""
    readonly property Skin skin: (land.item as Skinned)?.skin ?? null
    readonly property real side: painted && skin ? skin.inset : 0
    readonly property int across: side > 0 ? Qt.AlignLeft : Qt.AlignHCenter
    readonly property bool slipped: painted && (skin?.frame.slip ?? false)
    readonly property Shades pal: slipped ? Theme.slip : Ui.shadesOf(root)
    implicitWidth: (made.item as Said)?.words.implicitWidth ?? 0
    implicitHeight: (made.item as Said)?.words.implicitHeight ?? 0

    Loader {
        id: land
        anchors.fill: parent
        active: root.painted && root.visible
        anchors.bottomMargin: root.painted ? Math.max(0, Math.min(Ui.miniRoom, root.height - root.implicitHeight - Ui.sp(60))) : 0
        sourceComponent: Skinned { part: "Empty"; control: root }
    }

    // most lists are never empty
    property bool seen: false
    onVisibleChanged: if (visible) seen = true
    Component.onCompleted: if (visible) seen = true
    Loader { id: made; anchors.fill: land; active: root.seen; sourceComponent: Said {} }

    component Said: Item {
        readonly property Item words: words_
        Loader {
            x: words_.x - Ui.sp(34)
            y: words_.y - Ui.sp(22)
            width: words_.width + Ui.sp(68)
            height: words_.height + Ui.sp(46)
            active: root.scene === "player"
            sourceComponent: PopupBack { kind: "box" }
        }

        ColumnLayout {
            id: words_
            Place.slip: root.slipped
            readonly property real room: root.painted && root.skin?.frame.width > 0 ? Ui.sp(root.skin.frame.width) : root.width - 2 * root.side
            x: root.side > 0 ? root.side : (root.width - width) / 2
            y: root.painted ? root.skin?.foot ?? 0 : (root.height - height) / 2
            width: Math.min(implicitWidth, room)
            spacing: Ui.sp(root.painted ? 8 : 10)

            AppIcon {
                Layout.alignment: Qt.AlignHCenter
                visible: root.icon !== "" && !root.painted
                name: root.icon
                size: Ui.sp(44)
                color: root.hintColor
            }
            Text {
                id: headline
                readonly property var asked: [text, font, Math.min(Ui.sp(560), words_.room)]
                onAskedChanged: Layout.maximumWidth = Ui.balanced(headline, asked[2])
                Layout.alignment: root.across
                Layout.fillWidth: true
                text: root.title
                color: root.painted ? root.pal.text : root.titleColor
                font.pixelSize: Ui.tp(root.painted ? root.skin?.headline ?? 25 : Theme.bodySize)
                wrapMode: Text.Wrap
                horizontalAlignment: root.side > 0 ? Text.AlignLeft : Text.AlignHCenter
            }
            Text {
                Layout.alignment: root.across
                Layout.fillWidth: true
                Layout.maximumWidth: Ui.sp(560)
                visible: root.hint !== ""
                text: root.hint
                color: root.painted ? root.pal.text : root.hintColor
                font.pixelSize: Ui.tp(Theme.bodySize)
                wrapMode: Text.Wrap
                horizontalAlignment: root.side > 0 ? Text.AlignLeft : Text.AlignHCenter
            }
            GridLayout {
                Layout.alignment: root.across
                Layout.topMargin: Ui.sp(6)
                visible: root.actionText !== "" || root.otherText !== ""
                columnSpacing: Ui.sp(root.skin?.frame.apart ?? 10)
                rowSpacing: Ui.sp(8)
                columns: actionButton.visible && otherButton.visible && actionButton.implicitWidth + columnSpacing + otherButton.implicitWidth <= words_.room ? 2 : 1
                AppButton {
                    id: actionButton
                    Layout.alignment: root.across
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: words_.room
                    visible: text !== ""
                    iconName: root.actionIcon
                    text: root.actionText
                    onClicked: root.actionTriggered()
                    Loader {
                        active: actionButton.hovered && root.actionTip !== ""
                        sourceComponent: AppToolTip { parent: actionButton; text: root.actionTip; visible: true }
                    }
                }
                AppButton {
                    id: otherButton
                    Layout.alignment: root.across
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: words_.room
                    visible: text !== ""
                    secondary: true
                    iconName: root.otherIcon
                    text: root.otherText
                    onClicked: root.otherTriggered()
                    Loader {
                        active: otherButton.hovered && root.otherTip !== ""
                        sourceComponent: AppToolTip { parent: otherButton; text: root.otherTip; visible: true }
                    }
                }
            }
        }
    }
}

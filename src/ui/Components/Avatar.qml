pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: avatar
    property url source
    property string name: ""
    property bool cast: false
    property int place: 0
    readonly property bool ready: picture.status === Image.Ready
    implicitWidth: Ui.sp(46)
    implicitHeight: cast ? Math.round(width / Theme.look.cover.face) : implicitWidth

    Skinned { id: frame; anchors.fill: parent; part: "Face"; control: avatar }
    Item {
        parent: (frame.item as Skin)?.room ?? avatar
        anchors.fill: parent
        clip: !frame.skin?.cut
        Loader {
            anchors.fill: parent
            active: !!frame.skin?.cut
            sourceComponent: CutImage { source: picture; way: frame.skin.cut }
        }
        Text {
            anchors.centerIn: parent
            visible: !avatar.ready
            text: avatar.name.length > 0 ? Array.from(avatar.name)[0].toUpperCase() : "?"
            color: Ui.shadesOf(avatar).link
            font.pixelSize: Math.max(Ui.tp(Theme.captionSize), Math.round(avatar.height * 0.4))
        }
        Picture {
            id: picture
            visible: !frame.skin?.cut
            anchors.fill: parent
            source: avatar.source
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            verticalAlignment: Image.AlignTop
            sourceSize.width: Math.ceil(avatar.width * 1.5)
        }
    }
}

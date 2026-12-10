pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

Skin {
    id: look
    required property var control
    property var shots: []
    readonly property int shown: Math.min(4, shots.length)
    readonly property real wide: Ui.sp(120)
    // a print covers no more than the white edge of the next
    readonly property real step: Ui.sp(116)
    // index of the one looked at large, -1 for none
    property int at: -1

    function read() {
        const link = App.show.link
        shots = link ? App.keepsakes.photos(link) : []
        if (at >= shots.length) at = shots.length - 1
    }
    function words(shot) {
        return [shot.episode, Ui.dateText(new Date(shot.taken * 1000), "day")].filter(part => !!part).join(" · ")
    }
    Connections { target: App.keepsakes; function onPhotosChanged() { look.read() } }
    Connections { target: App.show; function onLinkChanged() { look.at = -1; look.read() } }
    Component.onCompleted: read()

    implicitWidth: shown === 0 ? 0 : wide + step * (shown - 1) + (shots.length > shown ? Ui.sp(46) : Ui.sp(6))
    implicitHeight: shown === 0 ? 0 : Math.round(wide * 0.7) + Ui.sp(20)

    Repeater {
        model: look.shots.slice(0, look.shown)
        delegate: ScrapPrint {
            id: print_
            required property int index
            required property var modelData
            x: index * look.step
            y: Ui.sp(8) + [0, 5, 1, 6][index]
            z: over.containsMouse ? 5 : look.shown - index
            width: look.wide
            source: modelData.file
            caption: look.words(modelData)
            rotation: over.containsMouse ? 0 : [-3.5, 2.5, -1.5, 3][index]
            scale: over.containsMouse ? 1.06 : 1
            Behavior on rotation { NumberAnimation { duration: Theme.dur(140) } }
            Behavior on scale { NumberAnimation { duration: Theme.dur(140) } }
            ScrapTape {
                x: parent.width * 0.3
                y: -Ui.sp(13)
                width: parent.width * 0.4
                height: Ui.sp(16)
                rotation: [3, -4, 2, -2][print_.index]
                pattern: ["yellow", "mint", "pink", "blue"][print_.index]
            }
            MouseArea {
                id: over
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.Button
                Accessible.name: print_.caption
                Accessible.onPressAction: look.at = print_.index
                onClicked: mouse => {
                    if (mouse.button === Qt.LeftButton) return look.at = print_.index
                    choices.active = true
                    const menu = choices.item as PhotoMenu
                    menu.index = print_.index
                    menu.file = print_.modelData.file
                    menu.popup(over, mouse.x, mouse.y)
                }
            }
        }
    }
    Text {
        visible: look.shots.length > look.shown
        x: look.wide + look.step * (look.shown - 1) + Ui.sp(10)
        anchors.verticalCenter: parent.verticalCenter
        text: "+" + (look.shots.length - look.shown)
        color: look.pal.sub
        font.pixelSize: Ui.tp(22)
        MouseArea {
            anchors { fill: parent; margins: -Ui.sp(10) }
            cursorShape: Qt.PointingHandCursor
            Accessible.role: Accessible.Button
            Accessible.name: parent.text
            Accessible.onPressAction: look.at = look.shown
            onClicked: look.at = look.shown
        }
    }

    component PhotoMenu: AppMenu {
        id: menu
        property int index: -1
        property string file: ""
        Action {
            text: qsTr("Look at it")
            icon.name: "image"
            onTriggered: look.at = menu.index
        }
        Action {
            text: qsTr("Take off the page")
            icon.name: "trash-2"
            onTriggered: {
                Sounds.play("tear", 1.3, 0.6)
                const photo = App.keepsakes.dropPhoto(menu.file)
                Ui.offerUndo(qsTr("Photo taken off the page"), () => App.keepsakes.restorePhoto(photo))
            }
        }
    }
    Loader { id: choices; active: false; sourceComponent: PhotoMenu {} }

    Loader {
        active: look.at >= 0
        sourceComponent: Popup {
            id: large
            parent: Overlay.overlay
            x: 0
            y: 0
            width: parent.width
            height: parent.height
            modal: true
            focus: true
            padding: 0
            visible: true
            closePolicy: Popup.CloseOnEscape
            readonly property var shot: look.shots[look.at] ?? ({ file: "", episode: "", taken: 0 })
            onClosed: look.at = -1
            function turn(by) {
                look.at = (look.at + by + look.shots.length) % look.shots.length
                Sounds.play("page", 1.2, 0.4)
            }
            Overlay.modal: Item {}
            background: Rectangle { color: look.pal.scrim }
            enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.dur(150) } }
            contentItem: Item {
                focus: true
                Keys.onLeftPressed: large.turn(-1)
                Keys.onRightPressed: large.turn(1)
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: large.close() }
                ScrapPrint {
                    id: big
                    anchors.centerIn: parent
                    width: Math.min(Ui.sp(900), parent.width - Ui.sp(180), (parent.height - Ui.sp(120)) * 1.6)
                    source: large.shot.file
                    caption: [look.words(large.shot), Ui.timeText(large.shot.at)].filter(part => part !== "").join(" · ")
                    rotation: look.at % 2 ? 0.8 : -0.8
                    MouseArea { anchors.fill: parent }
                    ScrapTape { x: -Ui.sp(62); y: -Ui.sp(17); width: Ui.sp(120); height: Ui.sp(30); rotation: -36; pattern: "yellow" }
                    ScrapTape { x: parent.width - Ui.sp(58); y: -Ui.sp(17); width: Ui.sp(120); height: Ui.sp(30); rotation: 36; pattern: "yellow" }
                }
                IconButton {
                    visible: look.shots.length > 1
                    anchors { right: big.left; rightMargin: Ui.sp(18); verticalCenter: parent.verticalCenter }
                    iconName: "chevron-left"
                    size: "large"
                    onPicture: true
                    tip: qsTr("Previous")
                    onClicked: large.turn(-1)
                }
                IconButton {
                    visible: look.shots.length > 1
                    anchors { left: big.right; leftMargin: Ui.sp(18); verticalCenter: parent.verticalCenter }
                    iconName: "chevron-right"
                    size: "large"
                    onPicture: true
                    tip: qsTr("Next")
                    onClicked: large.turn(1)
                }
                IconButton {
                    anchors { top: parent.top; right: parent.right; topMargin: Ui.barHeight + Ui.sp(10); rightMargin: Ui.sp(18) }
                    iconName: "x"
                    size: "large"
                    onPicture: true
                    tip: qsTr("Close")
                    onClicked: large.close()
                }
            }
        }
    }
}

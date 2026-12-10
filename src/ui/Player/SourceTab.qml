pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player

    function showPicked() { cards.reveal(servers.itemAtIndex(App.playlist.serverList.currentIndex)) }
    onVisibleChanged: if (visible) Qt.callLater(root.showPicked)
    Component.onCompleted: Qt.callLater(root.showPicked)

    // all of a list, since the page around it scrolls
    component Picks: ListView {
        id: picks
        property string none: ""
        Layout.fillWidth: true
        Layout.preferredHeight: count > 0 ? contentHeight : Ui.sp(40)
        interactive: false
        currentIndex: -1
        Text {
            visible: picks.count === 0
            anchors.verticalCenter: parent.verticalCenter
            text: picks.none
            color: Theme.onOverlayDim
            font.pixelSize: Ui.tp(Theme.bodySize)
        }
    }

    PanelCards {
        id: cards
        PanelCard {
            title: qsTr("Servers")
            icon: "layers"
            note: App.playlist.serverList.count > 1 ? App.playlist.serverList.count : ""
            Picks {
                id: servers
                none: qsTr("No servers")
                model: App.playlist.serverList
                section.property: "section"
                section.delegate: Item {
                    id: part
                    required property string section
                    width: servers.width
                    height: section === "" ? 0 : Ui.sp(28)
                    visible: section !== ""
                    Text {
                        anchors { bottom: parent.bottom; bottomMargin: Ui.sp(3) }
                        text: part.section === "broken" ? qsTr("Broken") : part.section === "dubbed" ? qsTr("Dubbed") : part.section === "subbed" ? qsTr("Subbed") : ""
                        color: part.section === "broken" ? Theme.onOverlayDanger : Theme.onOverlayDim
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                }
                delegate: PickRow {
                    required property string name
                    required property int index
                    required property int status
                    width: servers.width
                    text: name
                    chosen: index === App.playlist.serverList.currentIndex
                    pale: status === ServerListModel.Broken
                    mark: status === ServerListModel.Working ? Theme.onOverlaySuccess : pale ? Theme.onOverlayDanger : Theme.onOverlayFaint
                    onClicked: App.playlist.pickServer(index)
                }
            }
        }
        PanelCard {
            column: 1
            // the servers are then those of an episode that did not open
            visible: !App.playlist.failedHasServers
            title: qsTr("Quality")
            icon: "image"
            note: root.player.videoList.count > 1 ? root.player.videoList.count : ""
            Picks {
                id: qualities
                none: qsTr("Known once it plays")
                model: root.player.videoList
                delegate: PickRow {
                    required property string name
                    required property int index
                    required property bool locked
                    width: qualities.width
                    text: name
                    chosen: index === root.player.videoList.currentIndex
                    pale: locked
                    tag: locked ? qsTr("Members") : ""
                    onClicked: Ui.pickQuality(root.player, index, locked ? name : "")
                }
            }
        }
    }
}

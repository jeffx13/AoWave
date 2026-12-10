pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property PageTop page: {
        for (let at = control.parent; at; at = at.parent) if (at as PageTop) return at as PageTop
        return null
    }
    readonly property string scene: page?.scene ?? "downloads"
    // a search over all lists has a count of its own beside the results
    readonly property string counted: scene !== "library" || App.library.searchAllLists ? ""
                                      : App.library.displayedCount === 1 ? qsTr("1 show") : qsTr("%1 shows").arg(App.library.displayedCount)
    readonly property int unseen: App.library.displayedUnwatched

    implicitWidth: slip.width
    implicitHeight: Ui.sp(60)

    Item {
        id: slip
        width: words.width + Ui.sp(58)
        height: parent.height
        rotation: -0.7
        ScrapSlip { anchors.fill: parent }
        ScrapStroke {
            visible: look.counted !== ""
            x: words.x - Ui.sp(8)
            y: Ui.sp(46)
            width: first.width + Ui.sp(17)
            height: Ui.sp(9)
            shape: "mark"
            ink: look.pal.chosen
        }
        Row {
            id: words
            x: Ui.sp(24)
            height: parent.height
            Text {
                id: first
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: look.counted || look.control.text
                color: look.pal.text
                font.pixelSize: Ui.tp(look.counted !== "" ? 28 : 31)
            }
            Text {
                visible: look.counted !== "" && look.unseen > 0
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: "  ·  " + (look.unseen === 1 ? qsTr("1 episode to go") : qsTr("%1 episodes to go").arg(look.unseen.toLocaleString(Qt.locale(), "f", 0)))
                color: look.pal.text
                font.pixelSize: Ui.tp(28)
            }
        }
    }
}

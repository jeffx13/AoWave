pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool dark: Theme.night
    readonly property bool lined: control.cell !== undefined
    readonly property var inks: Scenes.inks(dark)
    ink: lined ? pal.text : dark ? "#f1e5cf" : "#33291f"
    rotation: lined ? 0 : [-0.3, 0.35, 0.2, -0.3][control.place % 4]
    Rectangle { visible: look.lined; y: parent.height + Ui.sp(2); width: parent.width; height: 1.5; color: look.inks.rule }
    Loader { anchors.fill: parent; active: !look.lined; sourceComponent: pocket }
    Component {
        id: pocket
        Item {
            id: holder
            readonly property bool filled: look.control.signedIn && !look.control.refused
            readonly property int linked: { void filled; void look.visible; return App.library.linkedShows(look.control.name) }
            Item {
                visible: holder.filled
                x: parent.width * 0.26
                y: -Ui.sp(30)
                width: parent.width * 0.54
                height: Ui.sp(58)
                ScrapPaper { anchors.fill: parent; color: look.dark ? "#5a4d40" : "#fffaee"; fall: [0, 3, 0, 4] }
                Rectangle { y: Ui.sp(26); width: parent.width; height: 1.5; color: look.inks.redRule }
                Text {
                    x: Ui.sp(18)
                    height: Ui.sp(28)
                    verticalAlignment: Text.AlignVCenter
                    textFormat: Text.RichText
                    text: (holder.linked === 1 ? qsTr("1 show") : qsTr("%1 shows").arg(holder.linked))
                          .replace(/\d+/, figure => '<span style="font-size:' + Ui.sp(25) + 'px">' + figure + '</span>')
                    color: look.dark ? "#f4ead9" : "#33291f"
                    font { pixelSize: Ui.tp(Theme.bodySize); italic: true }
                }
                Tinted {
                    anchors { right: parent.right; rightMargin: Ui.sp(14) }
                    y: Ui.sp(2)
                    width: Ui.sp(27)
                    height: width
                    rotation: -12
                    source: "qrc:/App/resources/themes/scrapbook/mark-round.webp"
                    ink: look.inks.stamp
                }
            }
            ScrapPocket { anchors.fill: parent; dim: holder.filled ? "kraft" : "pale" }
        }
    }
}

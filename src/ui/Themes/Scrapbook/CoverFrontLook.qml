pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

CoverFace {
    id: look
    required property ShowItem control
    readonly property int seed: Scenes.pick(control.showTitle, 97)
    readonly property real edge: control.inset
    readonly property color paper: Scenes.inks(Theme.night).print
    readonly property bool lead: !control.named && width > Ui.sp(150)
    readonly property bool counted: control.unseen > 0
    sign: marks.list
    nameInk: Theme.night ? look.pal.text : "#352c24"
    noteInk: Theme.night ? look.pal.sub : "#6b5a48"

    // a picture that lies askew has steps at its edges, which the paper covers
    Rectangle {
        visible: !look.control.waiting
        anchors { fill: parent; margins: look.edge - 1.5; bottomMargin: look.control.foot.height + look.edge - 1.5 }
        color: "transparent"
        antialiasing: true
        border { width: 2; color: look.paper }
    }
    Loader {
        anchors.fill: parent
        active: look.lead
        sourceComponent: Item {
            id: hung
            // the print itself, which the cover, the picture and this all lie on
            readonly property Item print_: look.parent?.parent ?? null
            ScrapHinge { id: swing }
            // the page's one print serves every show, and a new one hangs by both strips
            Connections {
                target: look.control
                function onShowTitleChanged() { swing.loose = 0; swing.angle = 0; swing.speed = 0; swing.gone = 0 }
            }
            Binding { target: look.parent; property: "z"; value: 1 }
            Binding { target: hung.print_; property: "transformOrigin"; value: swing.loose < 0 || swing.angle < 0 ? Item.TopRight : Item.TopLeft; when: swing.moving }
            Binding { target: hung.print_; property: "rotation"; value: swing.angle; when: swing.moving }
            MouseArea {
                anchors.fill: parent
                enabled: swing.loose !== 0
                cursorShape: enabled ? Qt.PointingHandCursor : undefined
                onClicked: swing.press()
            }
            ScrapPull { side: -1; hinge: swing; x: -Ui.sp(37); y: -Ui.sp(13); width: Ui.sp(70); height: Ui.sp(21); rotation: -40; pattern: "yellow" }
            ScrapPull { side: 1; hinge: swing; x: hung.width - Ui.sp(33); y: -Ui.sp(13); width: Ui.sp(70); height: Ui.sp(21); rotation: 40; pattern: "yellow" }
        }
    }

    Loader {
        anchors { fill: parent; margins: Ui.sp(14) }
        active: look.control.bare && !look.control.named
        sourceComponent: Text {
            text: look.control.showTitle
            color: "#352c24"
            font.pixelSize: Ui.tp(look.width < Ui.tp(170) ? 18 : 24)
            fontSizeMode: Text.Fit
            minimumPixelSize: Ui.tp(Theme.captionSize)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
            maximumLineCount: 6
            elide: Text.ElideRight
        }
    }

    Loader {
        anchors.fill: parent
        active: look.control.mended
        sourceComponent: Item {
            Component.onCompleted: Secrets.find("s-mend")
            ScrapMend { y: -Ui.sp(20) }
        }
    }

    // most covers bear no sign at all
    Loader {
        id: marks
        readonly property Item list: (item as CoverMarks)?.list ?? null
        anchors.fill: parent
        active: look.counted || look.control.libraryType >= 0 || look.control.done || look.control.fresh || look.control.selecting || look.control.selected
        sourceComponent: CoverMarks {
            list: kept
            ScrapCut {
                id: kept
                visible: look.counted || look.control.libraryType >= 0 || look.control.done
                anchors { right: parent.right; top: parent.top; margins: look.edge + Ui.sp(3) }
                width: Math.max(Ui.sp(27), count.visible ? count.implicitWidth + Ui.sp(13) : 0)
                height: Ui.sp(25)
                rotation: look.seed % 3 === 2 ? -3 : 4
                color: Theme.night ? "#e3d3ab" : "#f7ebc6"
                cut: [0, 0.04, 1, 0, 0.97, 1, 0.03, 0.96]
                rest: [1, 2, 1, 3]
                Text { id: count; visible: look.counted; anchors.centerIn: parent; text: look.control.unseen; color: "#352c24"; font.pixelSize: Ui.tp(Theme.captionSize) }
                AppIcon { visible: !look.counted; anchors.centerIn: parent; name: look.control.done ? "check" : Ui.libraryTypeIcons[look.control.libraryType] ?? "library"; size: Ui.sp(14); color: "#352c24" }
            }
            ScrapCut {
                id: tag
                readonly property bool fresh: look.control.fresh
                onFreshChanged: if (fresh && App.library.busy) slap.restart()
                NumberAnimation { id: slap; target: tag; property: "scale"; from: 1.9; to: 1; duration: Theme.dur(170); easing.type: Easing.InQuad }
                visible: fresh && !look.control.selecting && !look.control.selected
                x: -Ui.sp(8)
                // below the count on a small poster, where the two would meet
                y: kept.visible && x + width > kept.x - Ui.sp(2) ? kept.y + kept.height + Ui.sp(4) : Ui.sp(11)
                width: flag.implicitWidth + Ui.sp(21)
                height: Ui.sp(27)
                rotation: -4
                color: look.pal.primary
                cut: [0, 0, 0.97, 0.03, 1, 1, 0.02, 0.96]
                rest: [1, 3, 1, 3]
                Text { id: flag; x: Ui.sp(11); height: parent.height; verticalAlignment: Text.AlignVCenter; text: qsTr("New"); color: "#ffffff"; font.pixelSize: Ui.tp(16) }
            }
            Rectangle {
                visible: look.control.selecting && !look.control.selected
                x: -Ui.sp(11)
                y: -Ui.sp(11)
                width: Ui.sp(30)
                height: width
                radius: width / 2
                color: "#fffdf6"
                border { width: 2; color: "#352c24" }
            }

            Rectangle {
                visible: look.control.selected
                x: -Ui.sp(11)
                y: -Ui.sp(11)
                width: Ui.sp(30)
                height: width
                radius: width / 2
                color: look.pal.primary
                border { width: 2; color: "#fffdf6" }
                ScrapShade { z: -1; anchors.fill: parent; radius: width / 2; fall: [1, 2, 2, 5] }
                Tinted { anchors.centerIn: parent; width: Ui.sp(18); height: Ui.sp(16); source: "qrc:/App/resources/themes/scrapbook/tick.webp"; ink: "#ffffff" }
            }
        }
    }
}

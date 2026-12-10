pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

Item {
    id: reader
    objectName: "mangaReader"
    property int number: 1
    property bool special: false
    readonly property bool opened: popup.opened

    function openSpecial() {
        special = true
        popup.open()
    }
    function show(n) {
        special = false
        number = n
        if (n >= App.keepsakes.issues()) App.settings.setValue("manga/read", n)
        else Secrets.find("m-spine")
    }
    function open(n) {
        show(n)
        popup.open()
    }
    function close() { popup.close() }

    Popup {
        id: popup
        parent: Overlay.overlay
        y: Ui.barHeight
        width: parent ? parent.width : 0
        height: parent ? parent.height - Ui.barHeight : 0
        padding: 0
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        Overlay.modal: Item {}
        background: Rectangle { color: "#e6121011" }
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.dur(180) } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Theme.dur(140) } }

        contentItem: Loader {
            active: popup.visible
            focus: true
            sourceComponent: stage
        }
    }

    Component {
        id: stage
        FocusScope {
            id: view
            Place.over: true
            readonly property bool special: reader.special
            readonly property string feastId: feast.feast
            readonly property string feastName: feast.name
            readonly property int least: weekly.least
            focus: true

            MangaWeek { id: weekly; number: reader.number; least: Math.ceil(15 / view.k) }
            MangaDay { id: feast }
            readonly property var today: new Date(Ui.now)
            readonly property int year: today.getMonth() === 0 ? today.getFullYear() - 1 : today.getFullYear()
            property var yearly: ({})
            property var picks: []
            Component.onCompleted: if (reader.special) {
                const last = new Date(year, 11, 31)
                yearly = App.keepsakes.span(new Date(year, 0, 1), last < today ? last : today)
                picks = App.keepsakes.picks(8)
            }
            function show(row) {
                reader.close()
                if (Ui.hasDetails(row.provider)) App.openShowInfo(row.link, row.provider, row.title, row.cover)
                else Ui.playHistory(row)
            }
            // spread 0 is shut, 1 and 2 open, 3 turned over
            property int spread: 0
            property int from: 0
            property real t: 0
            readonly property bool turning: turn.running
            // of the pages, which one lies left and right in each spread, -1 for none
            readonly property var lies: [[-1, 0], [1, 2], [3, 4], [5, -1]]
            readonly property int low: Math.min(from, spread)
            readonly property int leftPage: turning ? lies[low][0] : lies[spread][0]
            readonly property int rightPage: turning ? lies[low + 1][1] : lies[spread][1]
            function go(to) {
                to = Math.max(0, Math.min(3, to))
                if (to === spread) return
                if (to === 3 && !reader.special) Secrets.find("m-back")
                turn.complete()
                if (Math.abs(to - spread) > 1 || !Theme.alive || Theme.reduceMotion) {
                    from = to
                    spread = to
                    return
                }
                from = spread
                spread = to
                turn.from = to > from ? 0 : 1
                turn.to = 1 - turn.from
                t = turn.from
                turn.start()
                Sounds.play("page")
            }
            function read(n) {
                turn.complete()
                reader.show(n)
                from = 0
                spread = 0
            }
            NumberAnimation { id: turn; target: view; property: "t"; duration: Theme.dur(240); easing.type: Easing.InOutSine }

            Keys.onPressed: event => {
                if ([Qt.Key_Right, Qt.Key_Down, Qt.Key_PageDown, Qt.Key_Space].includes(event.key)) go(spread + 1)
                else if ([Qt.Key_Left, Qt.Key_Up, Qt.Key_PageUp, Qt.Key_Backspace].includes(event.key)) go(spread - 1)
                else if (event.key === Qt.Key_Home) go(0)
                else if (event.key === Qt.Key_End) go(3)
                else return
                event.accepted = true
            }
            MouseArea { anchors.fill: parent; onClicked: reader.close() }
            WheelHandler {
                property real turned: 0
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    turned += event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
                    if (Math.abs(turned) < 120) return
                    view.go(view.spread + (turned < 0 ? 1 : -1))
                    turned = 0
                }
            }

            readonly property real k: Math.max(0.2, Math.min((width - 2 * Ui.sp(52)) / 1200, (height - Ui.sp(64)) / 850))
            // the widest message and its margin beside the open book
            Binding { target: Theme.look as MangaTheme; property: "crowded"; value: (view.width - 1200 * view.k) / 2 < Ui.sp(560 + Theme.look.toast.right) }
            // a Binding leaves its last value behind as it is destroyed
            Component.onDestruction: { const look = Theme.look as MangaTheme; if (look) look.crowded = false }
            readonly property real shift: {
                const at = s => s === 0 ? -300 : s === 3 ? 300 : 0
                return turning ? at(low) + (at(low + 1) - at(low)) * t : at(spread)
            }

            Item {
                id: book
                width: 1200
                height: 850
                scale: view.k
                x: (view.width - width) / 2 + view.shift * view.k
                y: (view.height - Ui.sp(50) - height) / 2

                Rectangle { visible: view.leftPage >= 0 || view.turning; x: 14; y: 18; width: 600; height: 850; color: "#70000000" }
                Rectangle { visible: view.rightPage >= 0 || view.turning; x: 614; y: 18; width: 600; height: 850; color: "#70000000" }
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        visible: view.rightPage >= 0
                        x: 1200 - 3 + index * 3
                        y: 4 + index * 3
                        width: 3
                        height: 842 - index * 6
                        color: index === 1 ? "#1b1718" : "#e9e4da"
                    }
                }
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        visible: view.leftPage >= 0
                        x: -index * 3
                        y: 4 + index * 3
                        width: 3
                        height: 842 - index * 6
                        color: index === 1 ? "#1b1718" : "#e9e4da"
                    }
                }

                MouseArea {
                    // a shut magazine opens and a turned one turns back; the table beside either is the table
                    x: view.spread === 0 ? 600 : 0
                    width: view.spread === 0 || view.spread === 3 ? 600 : 1200
                    height: 850
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => view.go(view.spread === 0 ? 1 : view.spread === 3 ? 2 : view.spread + (mouse.x > 600 ? 1 : -1))
                }

                MangaLeaf { id: p0; page: 0; scope: view; x: 600; visible: view.rightPage === 0; weekPage: Component { MangaIssueCover { week: weekly } } }
                MangaLeaf { id: p1; page: 1; scope: view; visible: view.leftPage === 1; weekPage: Component { MangaIssueNumbers { week: weekly } } }
                MangaLeaf { id: p2; page: 2; scope: view; x: 600; visible: view.rightPage === 2; weekPage: Component { MangaIssueHero { week: weekly } } }
                MangaLeaf { id: p3; page: 3; scope: view; visible: view.leftPage === 3; weekPage: Component { MangaIssueContents { week: weekly } } }
                MangaLeaf { id: p4; page: 4; scope: view; x: 600; visible: view.rightPage === 4; weekPage: Component { MangaIssueAhead { week: weekly; onGoTo: n => view.read(n) } } }
                MangaLeaf { id: p5; page: 5; scope: view; visible: view.leftPage === 5; weekPage: Component { MangaIssueLast { week: weekly } } }
                readonly property var all: [p0, p1, p2, p3, p4, p5]

                MangaTurning {
                    verso: view.leftPage >= 0
                    recto: view.rightPage >= 0
                    facing: view.turning ? book.all[view.lies[view.low][1]] : null
                    behind: view.turning ? book.all[view.lies[view.low + 1][0]] : null
                    t: view.t
                }

                function save() {
                    const name = "AoWave " + (reader.special ? feast.name : qsTr("No. %1").arg(reader.number))
                    if (view.spread === 0) Ui.savePicture(p0, name)
                    else if (view.spread === 3) Ui.savePicture(p5, name)
                    else Ui.savePicture(book, name)
                }
            }

            Row {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Ui.sp(14) }
                spacing: Ui.sp(10)
                IconButton { iconName: "chevron-left"; size: "large"; enabled: view.spread > 0; tip: qsTr("Previous page"); onClicked: view.go(view.spread - 1) }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Ui.sp(8)
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            width: Ui.sp(view.spread === index ? 26 : 10)
                            height: Ui.sp(10)
                            color: view.spread === index ? "#ffe200" : "#80fffdf8"
                            Behavior on width { NumberAnimation { duration: Theme.dur(140) } }
                            MouseArea { anchors { fill: parent; margins: -Ui.sp(5) } cursorShape: Qt.PointingHandCursor; onClicked: view.go(parent.index) }
                        }
                    }
                }
                IconButton { iconName: "chevron-right"; size: "large"; enabled: view.spread < 3; tip: qsTr("Next page"); onClicked: view.go(view.spread + 1) }
                Item { width: Ui.sp(20); height: 1 }
                AppButton { secondary: true; iconName: "download"; text: qsTr("Save as picture"); onClicked: book.save() }
                AppButton { secondary: true; iconName: "x"; text: qsTr("Close"); onClicked: reader.close() }
            }
        }
    }
}

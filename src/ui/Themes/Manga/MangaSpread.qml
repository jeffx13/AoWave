pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: spread
    readonly property var shots: {
        const seen = App.show.episodes.stills
        return seen.length < 3 ? [] : [0, 3, 8, 12, 13, 22].map(i => seen[Math.min(seen.length - 1, Math.floor(i * Math.max(1, seen.length / 24)))])
    }
    readonly property var flex: shots.length > 0 ? [1.3, 1, 1.15, 0.9, 1.2, 1] : [1.3, 1, 1.2, 0.9, 1.25, 1]
    readonly property real sum: flex.reduce((all, one) => all + one, 0)
    readonly property real lap: Ui.sp(18)
    readonly property real lean: Ui.sp(26)
    readonly property real unit: (width + lap * 5) / sum
    readonly property color paper: Theme.night ? "#cecbc7" : "#fbf9f3"
    Rectangle { anchors.fill: parent; color: spread.shots.length > 0 ? "#1b1718" : spread.paper }
    Repeater {
        model: 6
        delegate: Item {
            id: panel
            required property int index
            readonly property real from: spread.flex.slice(0, index).reduce((all, one) => all + one, 0) * spread.unit - spread.lap * index
            readonly property point a: Qt.point(index > 0 ? spread.lean : 0, 0)
            readonly property point c: Qt.point(width - (index < 5 ? spread.lean : 0), height)
            x: from
            width: spread.flex[index] * spread.unit
            height: spread.height - Ui.sp(9)
            Loader {
                anchors.fill: parent
                sourceComponent: spread.shots.length > 0 ? stills : sketched
            }
            Component {
                id: stills
                MangaPane { source: spread.shots[panel.index] ?? ""; light: Theme.night ? 0.8 : 1; a: panel.a; c: panel.c; rim: 3; edge: "#1b1718" }
            }
            Component {
                id: sketched
                Item {
                    MangaCut { anchors.fill: parent; a: panel.a; c: panel.c; rim: 2; edge: "#7fc4e8"; fill: spread.paper }
                    MangaSketch { anchors { fill: parent; leftMargin: Ui.sp(34); rightMargin: Ui.sp(34); topMargin: Ui.sp(12); bottomMargin: Ui.sp(20) } kind: [0, 1, 2, 3, 0, 1][panel.index] }
                }
            }
        }
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Ui.sp(9); color: Theme.night && spread.shots.length === 0 ? "#d1b900" : "#ffe200" }
}

pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property var rows: control["rows"]
    readonly property bool shows: control["covers"]
    readonly property real gap: Ui.sp(8)
    readonly property bool beside: shows && rows.length > 1 && width > Ui.sp(520)
    readonly property int rest: Math.max(0, rows.length - 1)
    readonly property real big: beside ? Math.max(Ui.sp(300), rest * high_ + (rest - 1) * gap) : Ui.sp(shows ? 290 : 250)
    readonly property real high_: Ui.sp(rest === 2 ? 190 : rest === 1 ? 260 : 130)
    readonly property real first: beside ? Math.round((width - gap) * 0.583) : width
    readonly property url somebody: {
        void App.library.historyModel.count
        return shows ? "" : App.library.historyModel.rowAt(rows[0]?.name.length ?? 0).cover ?? App.library.historyModel.rowAt(0).cover ?? ""
    }
    implicitHeight: shows ? (beside ? big : big + rest * (high_ + gap)) : big + Math.ceil(rest / 2) * (Ui.sp(46) + gap)

    component Panel: Item {
        id: panel
        property int rank: 0
        property url picture
        readonly property var row: look.rows[rank] ?? ({ name: "", figure: "" })
        readonly property bool main: rank === 0
        readonly property real foot: Ui.sp(look.shows ? 36 : 42)
        readonly property bool side: look.shows && !main
        readonly property bool opens: look.control["opens"](row)
        activeFocusOnTab: opens
        Keys.onPressed: event => {
            if (![Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key) || event.isAutoRepeat) return
            look.control["open"](row)
            event.accepted = true
        }
        Accessible.role: opens ? Accessible.Button : Accessible.StaticText
        Accessible.name: row.name + ", " + row.figure
        Accessible.onPressAction: look.control["open"](row)
        HoverHandler { id: hand; cursorShape: panel.opens ? Qt.PointingHandCursor : Qt.ArrowCursor }
        TapHandler { enabled: panel.opens; onTapped: look.control["open"](panel.row) }
        FocusRing { shown: panel.activeFocus; z: 1 }
        Loader { active: hand.hovered && (name.clipped || figure.truncated); sourceComponent: AppToolTip { parent: panel; text: panel.row.name + " · " + panel.row.figure; visible: true } }
        Rectangle { anchors.fill: parent; color: "transparent"; border { width: 3; color: look.pal.key } }
        Item {
            anchors { fill: parent; margins: 3; bottomMargin: panel.side ? 3 : panel.foot + 3 }
            clip: true
            Rectangle { anchors.fill: parent; color: "#fffdf8" }
            MangaFx { visible: !panel.side; anchors.fill: parent; mode: 0; from: Qt.point(width / 2, height / 2); to: Qt.point(width * 0.3, height * 0.34); paper: "#fffdf8"; seed: panel.rank + 2 }
            MangaPoster {
                id: art
                x: panel.side ? Ui.sp(40) : Math.round((parent.width - width) / 2)
                anchors.verticalCenter: parent.verticalCenter
                boxWide: panel.side ? parent.width * 0.3 : parent.width - Ui.sp(12)
                boxHigh: parent.height - Ui.sp(10)
                source: panel.picture
                decode: 480
                scale: hand.hovered ? 1.02 : 1
            }
        }
        Rectangle { visible: !panel.side; x: 3; y: parent.height - height - 3; width: parent.width - 6; height: panel.foot - 3; color: "#fffdf8" }
        MangaLabel {
            id: name
            x: panel.side ? 3 + art.x + art.width + Ui.sp(14) : Ui.sp(panel.main ? 12 : 9)
            y: panel.side ? parent.height / 2 - height - Ui.sp(2) : parent.height - 3 - (panel.foot - 3 + height) / 2
            size: panel.main ? 22 : 17
            text: panel.row.name
            most: panel.side ? parent.width - x - Ui.sp(10) : parent.width - x - figure.width - Ui.sp(24)
        }
        Text {
            id: figure
            x: panel.side ? name.x : look.shows ? parent.width - width - Ui.sp(14) : name.x + name.width + Ui.sp(10)
            y: panel.side ? parent.height / 2 + Ui.sp(4) : name.y + (name.height - height) / 2
            width: Math.min(implicitWidth, panel.side ? parent.width - x - Ui.sp(10) : panel.width * 0.55)
            text: panel.row.figure
            color: "#1b1718"
            font.pixelSize: Ui.tp(panel.main ? 17 : 15)
            wrapMode: panel.side ? Text.Wrap : Text.NoWrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        MangaCut {
            visible: look.shows
            width: Ui.sp(panel.main ? 78 : 34)
            height: Ui.sp(panel.main ? 80 : 33)
            fill: panel.main ? "#ffe200" : "#1b1718"
            c: Qt.point(width * 0.8, height)
            Text {
                anchors { centerIn: parent; horizontalCenterOffset: -parent.width * 0.06 }
                text: panel.rank + 1
                color: panel.main ? "#1b1718" : "#ffffff"
                font.pixelSize: Ui.tp(panel.main ? 62 : 22)
            }
        }
    }

    Panel {
        width: look.first
        height: look.big
        picture: look.shows ? look.rows[0]?.cover ?? "" : look.somebody
    }
    Repeater {
        model: look.shows ? look.rest : 0
        delegate: Panel {
            required property int index
            rank: index + 1
            x: look.beside ? look.first + look.gap : 0
            y: look.beside ? index * (look.high_ + look.gap) : look.big + look.gap + index * (look.high_ + look.gap)
            width: look.width - x
            height: look.high_
            picture: row.cover ?? ""
        }
    }
    Repeater {
        model: look.shows ? 0 : look.rest
        delegate: Rectangle {
            id: block
            required property int index
            readonly property var row: look.rows[index + 1] ?? ({ name: "", figure: "", value: 0 })
            readonly property int mate: index % 2 ? index : index + 2
            readonly property real share: mate < look.rows.length ? Math.max(0.36, Math.min(0.64, row.value / Math.max(1, row.value + look.rows[mate].value))) : 1
            Accessible.role: Accessible.StaticText
            Accessible.name: row.name + ", " + row.figure
            width: share === 1 ? look.width : (look.width - look.gap) * share
            x: index % 2 ? look.width - width : 0
            y: look.big + look.gap + Math.floor(index / 2) * (height + look.gap)
            height: Ui.sp(46)
            color: look.pal.key
            HoverHandler { id: over }
            Loader { active: over.hovered && kind.truncated; sourceComponent: AppToolTip { parent: block; text: block.row.name; visible: true } }
            Row {
                anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: Ui.sp(14) }
                spacing: Ui.sp(9)
                Text { id: kind; text: block.row.name; width: Math.min(implicitWidth, block.width - Ui.sp(110)); elide: Text.ElideRight; color: look.pal.card; font.pixelSize: Ui.tp(17) }
                Text { anchors.baseline: parent.children[0].baseline; text: block.row.figure; color: look.pal.card; font.pixelSize: Ui.tp(15) }
            }
        }
    }
}

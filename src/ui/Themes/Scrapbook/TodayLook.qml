pragma ComponentBehavior: Bound
import QtQuick
import QtQml.Models
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool dark: Theme.night
    readonly property var inks: Scenes.inks(dark)
    // kept as a JSON string, so that only a real change lays the sheet anew
    property string laid: "[]"
    readonly property var shows: JSON.parse(laid)
    readonly property int here: App.downloads.finishedToday
    readonly property int most: 3 * Math.ceil(height / Ui.sp(70))
    onMostChanged: Qt.callLater(gather)
    function tagOf(title) {
        const day = /^\d{4}-(\d\d-\d\d)/.exec(title)
        if (day) return day[1]
        const word = title.split(" ")[0]
        return /\d/.test(word) ? word : /\d+/.exec(title)?.[0] ?? word
    }
    function gather() {
        const midnight = new Date(Theme.now).setHours(0, 0, 0, 0) / 1000, all = []
        let show = null, count = 0
        for (let i = 0; i < rows.count && count < most; ++i) {
            const row = rows.objectAt(i) as Entry
            if (!row) continue
            if (row.isGroup) show = { title: row.title, cover: String(row.cover), rows: [] }
            else if (show && (row.taskRow >= 0 || row.at >= midnight)) {
                if (show.rows.length === 0) all.push(show)
                // with its key, since another row can come to the same place
                show.rows.push([i, row.key])
                ++count
            }
        }
        const words = JSON.stringify(all)
        if (words !== laid) laid = words
    }
    component Entry: QtObject {
        required property string key
        required property bool isGroup
        required property string title
        required property var cover
        required property int status
        required property int progress
        required property int taskRow
        required property real at
        required property bool watched
    }
    Instantiator {
        id: rows
        model: App.downloads.list
        delegate: Entry {}
        onObjectAdded: Qt.callLater(look.gather)
        onObjectRemoved: Qt.callLater(look.gather)
    }
    Connections {
        target: App.downloads
        function onOverviewChanged() { Qt.callLater(look.gather) }
    }

    Item {
        // nothing would stand on it on a day without downloads, whose share is below 0
        opacity: look.control.share >= 0 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
        x: Ui.sp(2)
        y: Ui.sp(56)
        width: Ui.sp(160)
        height: Math.min(Ui.sp(70) + stamps.height + Ui.sp(12), parent.height - y - Ui.sp(24))
        rotation: 0.5
        ScrapPaper { anchors.fill: parent; fall: [1, 2, 5, 10] }
        Rectangle {
            width: Ui.sp(12)
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#12000000" }
                GradientStop { position: 1; color: "#00000000" }
            }
        }
        ScrapTape { x: (parent.width - width) / 2; y: -Ui.sp(11); width: Ui.sp(84); height: Ui.sp(22); rotation: -2; pattern: "mint" }
        Text {
            x: Ui.sp(12)
            y: Ui.sp(12)
            width: parent.width - 2 * x
            height: Ui.sp(44)
            verticalAlignment: Text.AlignVCenter
            textFormat: Text.RichText
            text: qsTr("%1 of %2 here").arg('<span style="font-size:' + Ui.sp(32) + 'px">' + look.here + '</span>').arg(look.here + App.downloads.taskCount)
            color: look.pal.text
            font.pixelSize: Ui.tp(Theme.captionSize)
            wrapMode: Text.NoWrap
        }
        Item {
            y: Ui.sp(62)
            width: parent.width
            height: parent.height - y
            clip: true
            Column {
                id: stamps
                x: Ui.sp(11)
                width: parent.width - 2 * x
                spacing: Ui.sp(8)
                Repeater {
                    model: look.shows
                    delegate: Column {
                        id: show
                        required property var modelData
                        width: stamps.width
                        spacing: Ui.sp(8)
                        Rectangle { width: parent.width; height: 1.5; color: look.inks.rule }
                        Text {
                            width: parent.width
                            text: show.modelData.title
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: look.pal.sub
                            font.pixelSize: Ui.tp(Theme.captionSize)
                        }
                        Grid {
                            columns: 3
                            columnSpacing: Ui.sp(9)
                            rowSpacing: Ui.sp(7)
                            Repeater {
                                model: show.modelData.rows
                                delegate: ScrapStamp {
                                    required property var modelData
                                    readonly property var row: rows.objectAt(modelData[0])
                                    cover: show.modelData.cover
                                    label: look.tagOf(String(row?.title ?? ""))
                                    stage: !row ? "waiting" : row.taskRow < 0 ? "done" : ["waiting", "running", "paused", "failed"][row.status] ?? "waiting"
                                    share: (row?.progress ?? 0) / 100
                                    seen: row?.watched ?? false
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

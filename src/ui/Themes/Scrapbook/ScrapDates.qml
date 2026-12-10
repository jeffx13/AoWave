import QtQuick
import App

QtObject {
    // as App.keepsakes.story has it
    property var story: ({})
    readonly property bool there: !!story.from
    readonly property date from: new Date((story.from ?? "1970-01-01") + "T00:00:00")
    readonly property date to: new Date((story.to ?? "1970-01-01") + "T00:00:00")
    readonly property int span: Math.round((to - from) / 86400000) + 1
    readonly property string when: !there ? "" : span === 1 ? Ui.dateText(from, "dayLongYear")
        : qsTr("From %1 to %2").arg(Ui.dateText(from, "dayLong")).arg(Ui.dateText(to, "dayLongYear"))
    readonly property string long_: !there || span === 1 ? "" : span === 2 ? qsTr("2 days and 1 night")
        : qsTr("%1 days and %2 nights").arg(span).arg(span - 1)
    readonly property string time: !there ? "" : [(story.episodes ?? 0) > 1 ? qsTr("%1 episodes").arg(story.episodes) : "",
                                                  Ui.spanText(story.seconds ?? 0),
                                                  (story.days ?? 0) > 1 ? qsTr("watched on %1 days").arg(story.days) : ""].filter(part => part !== "").join(" · ")
    readonly property string late: (story.late ?? 0) >= 300 ? qsTr("%1 of it after 1 in the morning").arg(Ui.spanText(story.late)) : ""
}

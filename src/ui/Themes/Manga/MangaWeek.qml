import QtQuick
import App

QtObject {
    id: week
    property int number: 1
    // the smallest letters in page units, so that none of a printed page is under 15 on screen
    property real least: 18
    property var data: number > 0 ? App.keepsakes.issue(number) : ({})
    readonly property bool latest: number >= App.keepsakes.issues()
    property var schedule: App.library.airingSchedule()

    readonly property real seconds: data.seconds ?? 0
    readonly property int episodes: data.episodes ?? 0
    readonly property real before: data.before ?? 0
    readonly property var days: data.days ?? [0, 0, 0, 0, 0, 0, 0]
    readonly property var shows: data.all ?? []
    readonly property var hero: seconds > 0 && shows.length > 0 ? shows[0] : null
    readonly property var begun: data.begun ?? []
    readonly property var done: data.done ?? []
    readonly property var late: data.late ?? null
    readonly property var spree: data.spree ?? null
    readonly property int activeDays: days.filter(seconds => seconds > 0).length
    readonly property date from: day(data.from)
    readonly property date out: new Date(from.getFullYear(), from.getMonth(), from.getDate() + 7)

    function span(seconds) { return Ui.spanText(seconds).replace(/ /g, "\u00a0") }
    function day(iso) { return iso ? new Date(iso + "T00:00:00") : new Date() }
    function weekday(iso) { return Qt.locale().dayName(day(iso).getDay(), Locale.LongFormat) }
    function count(n) { return n === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(n) }
    function showFor(title) { return shows.find(show => show.title === title) ?? null }

    // seeded by the number, so that a week always reads the same
    function dice(salt) {
        const s = Math.sin(number * 91.7 + salt * 47.3) * 43758.5453
        return s - Math.floor(s)
    }
    function pick(list, salt) { return list[Math.floor(dice(salt) * list.length) % list.length] }

    // {kind, text} for what really happened, the loudest first
    readonly property var headlines: {
        const found = []
        // a title may end in its own mark, so the headline's mark after it is dropped
        const say = (kind, weight, text) => found.push({ kind: kind, text: text.replace(/([!?…])[!.…]/g, "$1"), weight: weight + 36 * dice(found.length + 3) - 18 })
        if (seconds <= 0) {
            say("quiet", 100, pick([qsTr("A week of silence!"), qsTr("Not one episode!"), qsTr("Where did the hero go?")], 1))
            say("quiet", 20, pick([qsTr("The pages stay blank!"), qsTr("The screen rested!")], 2))
            if (before > 0) say("less", 40, qsTr("%1 the week before…").arg(span(before)))
            return found.sort((a, b) => b.weight - a.weight)
        }
        const time = span(seconds)
        say("hours", 48, pick([qsTr("%1 of pure action!"), qsTr("The hero sat for %1!"), qsTr("%1 in front of the screen!")], 4).arg(time))
        if (episodes === 1) say("episodes", 40, pick([qsTr("One episode. Just one!"), qsTr("A single episode!")], 5))
        else if (episodes > 1) say("episodes", 46, pick([qsTr("%1 episodes devoured!"), qsTr("%1 episodes down!"), qsTr("The count: %1 episodes!")], 5).arg(episodes))
        if (spree) say("spree", 80, pick([qsTr("%1 episodes of %2 in one day!"), qsTr("%1 in a day: the %2 spree!"), qsTr("%1 episodes! %2 would not stop!")], 6)
                                        .arg(spree.episodes).arg(spree.title))
        if (late) say("late", 75, pick([qsTr("Still up at %1:00 on %2!"), qsTr("%1:00 on %2 and still watching!"), qsTr("%1 in the morning! On a %2!")], 7)
                                      .arg(late.hour).arg(weekday(late.day)))
        if (done.length === 1) say("done", 92, pick([qsTr("%1 is over!"), qsTr("The end of %1!"), qsTr("%1, seen to the last!")], 8).arg(done[0]))
        else if (done.length > 1) say("done", 92, pick([qsTr("%1 shows finished in one week!"), qsTr("%1 endings at once!")], 8).arg(done.length))
        if (begun.length === 1) say("begun", 55, pick([qsTr("A new saga: %1!"), qsTr("%1 begins!"), qsTr("Enter %1!")], 9).arg(begun[0]))
        else if (begun.length > 1) say("begun", 55, pick([qsTr("%1 new sagas begin!"), qsTr("%1 fresh starts!")], 9).arg(begun.length))
        const change = seconds - before
        if (number === 1) say("first", 95, pick([qsTr("The first issue!"), qsTr("It all begins!")], 10))
        else if (before <= 0) say("back", 60, pick([qsTr("Back after a week away!"), qsTr("The hero returns!")], 10))
        else if (change >= 1800) say("more", 60, pick([qsTr("%1 more than last week!"), qsTr("Power up! %1 more!"), qsTr("Last week beaten by %1!")], 11).arg(span(change)))
        else if (change <= -1800) say("less", 45, pick([qsTr("%1 less than last week…"), qsTr("A quieter one: %1 less"), qsTr("The hero rests: %1 less")], 11).arg(span(-change)))
        if (activeDays === 7) say("daily", 68, pick([qsTr("All seven days!"), qsTr("Not a day missed!")], 12))
        else if (activeDays === 1) say("daily", 36, qsTr("Everything on %1!").arg(Qt.locale().dayName((days.findIndex(s => s > 0) + 1) % 7, Locale.LongFormat)))
        else if (days[5] + days[6] > 0.6 * seconds) say("weekend", 42, pick([qsTr("The weekend did it!"), qsTr("Weekend rampage!")], 13))
        if (hero && shows.length > 1 && hero.seconds > 0.5 * seconds)
            say("top", 50, pick([qsTr("%1 took over the week!"), qsTr("%1 rules the week!")], 14).arg(hero.title))
        return found.sort((a, b) => b.weight - a.weight)
    }
}

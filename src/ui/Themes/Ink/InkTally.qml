import QtQuick
import App

Item {
    id: tally
    readonly property int shows: App.library.displayedCount
    readonly property int ahead: App.library.displayedUnwatched
    function large(figure) { return '<span style="font-size:' + Ui.sp(27) + 'px">' + figure.toLocaleString(Qt.locale(), "f", 0) + "</span>" }
    // a search over all lists has a count of its own beside the results
    visible: shows > 0 && !App.library.searchAllLists
    Tinted { y: Ui.sp(3); width: Ui.sp(32); height: Ui.sp(56); source: "qrc:/App/resources/themes/ink/collector.webp"; ink: Theme.pal.primary }
    component Line: Text {
        x: Ui.sp(46)
        textFormat: Text.RichText
        color: Theme.pal.text
        font.pixelSize: Ui.tp(17)
    }
    Line { y: Ui.sp(3); text: (tally.shows === 1 ? qsTr("1 show") : qsTr("%1 shows")).replace(/%?1/, tally.large(tally.shows)) }
    Line {
        visible: tally.ahead > 0
        y: Ui.sp(40)
        text: (tally.ahead === 1 ? qsTr("1 episode to go") : qsTr("%1 episodes to go")).replace(/%?1/, tally.large(tally.ahead))
    }
}

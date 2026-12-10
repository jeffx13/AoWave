pragma ComponentBehavior: Bound
import QtQuick
import App

FocusScope {
    id: finale
    // as Library.finishedShow, with shots for the episodes that have a picture, at the ms each was watched
    property var show: ({})
    property int score: 0
    property bool shown: false
    readonly property var services: !show.link ? [] : App.trackers.authenticatedNames().filter(name => App.links.entry(show.link, name).valid)
    readonly property string sum: [
        (show.episodes ?? 0) < 2 ? "" : qsTr("%1 episodes").arg(show.episodes),
        (show.days ?? 0) < 1 ? "" : show.days === 1 ? qsTr("1 day") : qsTr("%1 days").arg(show.days),
        (show.seconds ?? 0) < 60 ? "" : Ui.spanText(show.seconds)
    ].filter(part => part !== "").join(" · ")

    // by link, as Details may show another one by the time a show ends
    property var genres: ({})
    Connections {
        target: App.show
        function onShowChanged() {
            if (App.show.genresString) finale.genres[App.show.link] = App.show.genresString.split(",")[0].trim()
        }
    }

    function present(data) {
        if (!data.title) return
        data.genre = genres[data.link] ?? data.genre ?? ""
        show = data
        score = 0
        shown = true
        if (visible) forceActiveFocus()
    }
    function close() { shown = false }
    function rate(points) {
        score = points
        for (const name of services) {
            const features = App.trackers.features(name), link = App.links.entry(show.link, name)
            const changes = { remoteId: link.remoteId, score: points * features.scale.max / 10 }
            // a show on no list of the tracker's joins one; an entry never read may be on it
            if (link.status === "" && (link.read || link.total > 0)) {
                const seen = App.links.numberIn(show.link, link, name) || show.episodes
                const done = link.total > 0 && seen >= link.total
                Object.assign(changes, { status: features.statuses[done ? 2 : 0], progress: link.total > 0 ? Math.min(seen, link.total) : seen })
            }
            App.trackers.pushEntry(name, show.link, changes)
        }
    }
    function more() {
        close()
        Ui.pendingGenre = { provider: show.provider, genre: show.genre }
        Ui.showPage(MainWindow.Browse)
    }

    activeFocusOnTab: true
    Component.onCompleted: MainWindow.keepTabIn(finale)
    visible: opacity > 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.dur(finale.shown ? 500 : 180) } }
    // what cannot be seen yet takes no focus
    onVisibleChanged: if (visible && shown) forceActiveFocus()
    Keys.onEscapePressed: close()
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }
    Skinned { anchors.fill: parent; active: finale.visible; part: "Finale"; control: finale }
}

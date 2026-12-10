pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property PageTop control
    readonly property string scene: control.scene
    readonly property bool yellow: scene === "browse" || scene === "library"
    readonly property bool magenta: scene === "history" || scene === "statistics"
    steady: true
    foot: Ui.barHeight + 3
    tall: scene === "library" ? Ui.sp(shelf.length > 0 ? 224 : 108) : 0

    MangaCast { id: cast }
    readonly property var covers: cast.covers

    Loader {
        anchors.fill: parent
        sourceComponent: ({ downloads: downloadsTop, browse: browseTop, details: detailsTop, library: libraryTop, history: historyTop, statistics: historyTop })[look.scene] ?? settingsTop
    }

    Component {
        id: browseTop
        Rectangle {
            color: "#1b1718"
            Loader { anchors.fill: parent; active: look.control.slim; sourceComponent: MangaHead { height: parent.height } }
        }
    }

    Component {
        id: detailsTop
        Item {
            id: opening
            readonly property real high: Ui.sp(192)
            readonly property string address: String(look.control.picture)
            readonly property string page: App.show.link
            readonly property bool own: address === "" || wide.gone
            property bool late: false
            property bool covered: false
            property string before: ""
            Component.onCompleted: { late = false; before = address }
            onPageChanged: { late = false; slide.complete() }
            onAddressChanged: {
                late = before === "" && address !== "" && page !== "" && page === App.show.link
                covered = false
                before = address
            }
            Loader {
                anchors { left: parent.left; right: parent.right }
                height: opening.high
                active: opening.own || opening.late && !opening.covered
                sourceComponent: MangaSpread {}
            }
            MangaPane {
                id: wide
                visible: !opening.own && (!opening.late || there === 1)
                onThereChanged: {
                    if (there < 1 || !opening.late) return
                    if (Theme.alive && !Theme.reduceMotion) slide.start()
                    else opening.covered = true
                }
                NumberAnimation { id: slide; target: wide; property: "x"; from: wide.width; to: 0; duration: Theme.dur(260); easing { type: Easing.OutBack; overshoot: 0.35 } onFinished: opening.covered = true }
                width: parent.width
                height: opening.high
                source: look.control.picture
                light: Theme.night ? 0.8 : 1
                crop: 0.5
                c: Qt.point(width, height * 0.78)
                rim: 4
                a: Qt.point(-9, -9)
                b: Qt.point(width + 9, -9)
                d: Qt.point(-9, height)
                // 1360 wide is fine enough for the drawing that rubbing brings out
                wide: 1360
                MangaRub { visible: wide.ready; pane: wide; link: App.show.link }
            }
            MangaSky { width: parent.width; height: opening.high }
        }
    }

    property var shelf: []
    property int left_: 0
    function gather() {
        const fresh = App.library.freshShows(), order = App.library.ongoing.map(row => row.link), rows = []
        for (let i = 0; i < books.count; ++i) put(books.objectAt(i), i, order, fresh, rows)
        left_ = rows.reduce((all, one) => all + one.left, 0)
        shelf = rows.sort((x, y) => x.rank - y.rank).slice(0, 5)
    }
    function put(one: var, place: int, order: var, fresh: var, rows: var) {
        if (!one || one.unwatchedEpisodes <= 0) return
        const at = order.indexOf(one.link)
        rows.push({ link: one.link, title: one.title, cover: one.cover, left: one.unwatchedEpisodes, total: one.totalEpisodes, fresh: fresh.includes(one.link),
                    rank: (fresh.includes(one.link) ? 0 : 1000) + (at < 0 ? 100 + place : at) })
    }
    Instantiator {
        id: books
        model: look.scene === "library" ? App.library : null
        delegate: QtObject {
            required property string title
            required property string cover
            required property string link
            required property int unwatchedEpisodes
            required property int totalEpisodes
            onUnwatchedEpisodesChanged: Qt.callLater(look.gather)
        }
        onObjectAdded: Qt.callLater(look.gather)
        onObjectRemoved: Qt.callLater(look.gather)
    }
    Connections {
        target: look.scene === "library" ? App.library : null
        function onNotificationsChanged() { Qt.callLater(look.gather) }
        function onOngoingChanged() { Qt.callLater(look.gather) }
    }
    Component {
        id: libraryTop
        MangaShelf { rows: look.shelf; count: App.library.displayedCount; left_: look.left_ }
    }

    Component {
        id: downloadsTop
        Rectangle {
            color: Theme.night ? "#0086c4" : "#00a0e9"
            clip: true
            Picture { anchors.fill: parent; source: "qrc:/App/resources/themes/manga/speed.webp"; opacity: 0.92; asynchronous: true; mipmap: true }
            MangaSky { anchors.fill: parent; ink: "#1b1718" }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: Theme.night ? "#0d0b0c" : "#1b1718" }
        }
    }

    Component { id: historyTop; MangaFan { covers: look.covers } }

    Component { id: settingsTop; MangaBand { sub: look.scene === "logs" ? "logs" : look.control.sub } }

    MangaPeek { id: eyes; parent: look.control; z: 2; x: look.width - Ui.sp(150) - width }
    Connections {
        target: Ui
        enabled: look.visible && look.scene === "browse"
        function onVisit() {
            if (Math.floor(Date.now() / 5000) % 2 === 1 && look.width > Ui.sp(1200) && look.control.gone < 1) eyes.visit(cast.at(Math.floor(Math.random() * 16)))
        }
    }

    Item {
        parent: look.control
        visible: look.control.gone > Ui.sp(6)
        z: 1
        y: look.control.gone
        width: look.control.width
        height: look.foot
        clip: true
        MangaPaper { visible: !look.yellow && !look.magenta; anchors.fill: parent }
        Rectangle {
            anchors.fill: parent
            color: look.yellow ? (Theme.night ? "#e5c900" : "#ffe200") : look.magenta ? (Theme.night ? "#c5006c" : "#e5007f") : "transparent"
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: look.yellow || look.magenta ? "#1b1718" : look.pal.key }
        // only where nothing is written on the strip
        Loader { active: look.scene !== "details"; anchors.fill: parent; sourceComponent: Item { MangaRunner {} } }
    }
}

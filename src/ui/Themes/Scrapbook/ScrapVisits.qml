pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: visits
    required property PageTop head
    // nothing comes onto a show's own picture or a head scrolled away
    readonly property bool there: visible && head.scene !== "details" && head.gone === 0 && App.settings.visitors
                                  && Theme.alive && !Theme.reduceMotion && !Ui.root?.["miniPlayer"]
    property string last: ""
    property string now: ""
    property var what: ({})
    property point at
    property real small: 1
    clip: true

    function frameOf(show) { return App.keepsakes.lastFrame(show.link) || (show.cover ?? "") }
    // room that covers no words or controls; the foot is left free for tabs
    function place(wide, high) {
        const board = Scenes.kept.board
        const top = Ui.sp(16), foot = Ui.sp(head.scene === "library" ? 50 : 24)
        const most = Math.min(1, (height - top - foot) / high)
        if (!board || most < 0.4) return false
        board.survey()
        for (const k of [most, most * 0.75, 0.4]) {
            const w = wide * k, h = high * k
            for (let x = width - w - Ui.sp(16); x >= Ui.sp(16); x -= Ui.sp(30))
                for (let y = height - foot - h; y >= top; y -= Ui.sp(24)) {
                    const middle = mapToItem(board, x + w / 2, y + h / 2)
                    if (!board.free(middle.x, middle.y, w * 1.35, h * 1.3)) continue
                    at = Qt.point(x, y)
                    small = k
                    return true
                }
        }
        return false
    }
    function choose() {
        const month = App.keepsakes.month(0)
        const shows = month.shows ?? []
        let photos = month.photos ?? []
        if (!photos.length && App.keepsakes.months() > 0) photos = App.keepsakes.month(1).photos ?? []
        const pool = shows.length ? ["postcard", "stamp"] : ["stamp"]
        if (photos.length) pool.push("memory")
        if (World.weather === "fog") pool.push("glassine", "glassine")
        if (World.wind > 0.4 || World.season === "autumn") pool.push("blown", "blown")
        const open = pool.filter(one => one !== last)
        const from = open.length ? open : pool
        const pick = from[Math.floor(Math.random() * from.length)]
        if (pick === "postcard") {
            const show = shows[Math.floor(Math.random() * shows.length)]
            what = { picture: frameOf(show), title: show.title, show: show }
        } else if (pick === "memory") {
            what = photos[Math.floor(Math.random() * photos.length)]
        }
        return pick
    }
    function visit() {
        if (now !== "" || !there) return
        const pick = choose()
        const size = pick === "postcard" ? [264, 184] : pick === "memory" ? [220, 156] : pick === "stamp" ? [130, 130] : [0, 0]
        if (size[0] > 0 && !place(Ui.sp(size[0]), Ui.sp(size[1]))) return
        now = last = pick
    }
    function stub() {
        if (now !== "" || !there || !Scenes.kept.stub || !place(Ui.sp(286), Ui.sp(92))) return
        what = Scenes.kept.stub
        now = "stub"
    }
    function over() { now = "" }

    Connections {
        target: Ui
        enabled: visits.visible
        function onVisit() { visits.visit() }
    }
    onThereChanged: {
        if (!there) over()
        else if (Scenes.kept.stub) wait.restart()
    }
    Timer { id: wait; interval: 700; onTriggered: visits.stub() }

    Loader {
        x: visits.at.x
        y: visits.at.y
        active: visits.now === "postcard" || visits.now === "memory" || visits.now === "stub"
        sourceComponent: Item {
            id: caller
            readonly property bool mail: visits.now === "postcard"
            readonly property bool ticket: visits.now === "stub"
            property real out: 0
            Loader {
                y: (1 - caller.out) * Ui.sp(20)
                opacity: caller.out
                sourceComponent: caller.ticket ? stubbed : caller.mail ? postcard : snapshot
                transformOrigin: Item.TopLeft
                scale: visits.small
                rotation: caller.mail ? -3 : caller.ticket ? -2 : 3
                MouseArea {
                    id: hand
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    Accessible.role: Accessible.Button
                    Accessible.name: caller.mail || caller.ticket ? visits.what.title ?? "" : qsTr("A snapshot")
                    Accessible.onPressAction: open()
                    onClicked: mouse => mouse.button === Qt.RightButton ? leave.start() : open()
                    function open() {
                        if (caller.ticket) return leave.start()
                        const show = caller.mail ? visits.what.show : App.keepsakes.month(0).all.concat(App.keepsakes.month(1).all).find(one => one.link === visits.what.link)
                        Secrets.find("s-post")
                        visits.over()
                        if (show) App.openShowInfo(show.link, show.provider, show.title, show.cover)
                    }
                }
            }
            Component { id: postcard; ScrapPostcard { picture: visits.what.picture ?? ""; title: visits.small < 0.9 ? "" : visits.what.title ?? "" } }
            Component {
                id: snapshot
                ScrapPrint {
                    width: Ui.sp(220)
                    source: visits.what.file ?? ""
                    // one shrunk into a low painting would have words too small to read
                    caption: visits.small < 0.9 ? "" : [visits.what.episode, Ui.dateText(new Date((visits.what.taken ?? 0) * 1000), "day")].filter(part => !!part).join(" · ")
                }
            }
            Component {
                id: stubbed
                Item {
                    width: Ui.sp(286)
                    height: Ui.sp(92)
                    ScrapTicket { anchors.fill: parent; stub: "video"; pattern: ["red", "blue", "gold", "green"][Scenes.pick(visits.what.link ?? "", 4)] }
                    Column {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Ui.sp(90); rightMargin: Ui.sp(10) }
                        Text { width: parent.width; text: visits.what.title ?? ""; textFormat: Text.PlainText; elide: Text.ElideRight; color: Theme.night ? "#f4ead9" : "#30271f"; font.pixelSize: Ui.tp(18) }
                        Text { width: parent.width; text: visits.what.episode ?? ""; textFormat: Text.PlainText; elide: Text.ElideRight; color: Theme.night ? "#e4d9c6" : "#4a3f33"; font.pixelSize: Ui.tp(Theme.bodySize) }
                        Text { width: parent.width; text: visits.what.seat ?? ""; elide: Text.ElideRight; color: Theme.night ? "#e4d9c6" : "#7d1d10"; font.pixelSize: Ui.tp(Theme.captionSize) }
                    }
                }
            }
            NumberAnimation { target: caller; property: "out"; from: 0; to: 1; duration: 500; running: true; easing.type: Easing.OutCubic; onStarted: Sounds.play("page", 1.1, 0.5) } // uilint: ok comes by itself
            Timer { interval: 9000; running: !hand.containsMouse; onTriggered: leave.start() }
            SequentialAnimation {
                id: leave
                NumberAnimation { target: caller; property: "out"; to: 0; duration: 300; easing.type: Easing.InCubic } // uilint: ok leaves by itself
                // the ticket is forgotten only here, so a page left early hands it to the next
                ScriptAction { script: { if (caller.ticket) Scenes.kept.stub = null; visits.over() } }
            }
        }
    }

    Loader {
        x: visits.at.x
        y: visits.at.y
        active: visits.now === "stamp"
        sourceComponent: Item {
            id: stamped
            property real k: 0
            width: Ui.sp(130) * visits.small
            height: width
            ScrapPostmark {
                anchors.centerIn: parent
                day: new Date()
                rotation: -12
                scale: stamped.width / Math.max(1, width) * (1.3 - 0.3 * Math.min(1, stamped.k / 0.85))
                opacity: stamped.k
            }
            SequentialAnimation {
                running: true
                NumberAnimation { target: stamped; property: "k"; to: 0.85; duration: 160 } // uilint: ok comes by itself
                ScriptAction { script: Sounds.play("knock", 1.1, 0.6) }
                PauseAnimation { duration: 7000 }
                NumberAnimation { target: stamped; property: "k"; to: 0; duration: 1200 } // uilint: ok fades by itself
                ScriptAction { script: visits.over() }
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: visits.now === "blown"
        sourceComponent: Item {
            id: gust
            property real t: 0
            ScrapTicket {
                width: Ui.sp(160)
                height: Ui.sp(42)
                stub: "video"
                pattern: ["red", "blue", "gold", "green"][Math.floor(Math.random() * 4)]
                x: gust.width - (gust.width + width) * gust.t
                y: gust.height - Ui.sp(70) - Math.abs(Math.sin(gust.t * 9)) * Ui.sp(34)
                rotation: -gust.t * 540 + Math.sin(gust.t * 17) * 20
            }
            NumberAnimation { target: gust; property: "t"; from: 0; to: 1; duration: 3800; running: true; onStarted: Sounds.play("whoosh", 1, 0.45); onFinished: visits.over() } // uilint: ok comes by itself
        }
    }

    Loader {
        anchors.fill: parent
        active: visits.now === "glassine"
        sourceComponent: Item {
            id: mist
            property real t: 0
            ScrapPic {
                width: mist.width * 0.6
                height: mist.height
                x: mist.width - (mist.width + width) * mist.t
                rotation: -3 + mist.t * 5
                name: "paper"
                lap: Qt.size(Ui.sp(720), Ui.sp(720))
                opacity: 0.42 * Math.sin(mist.t * Math.PI)
                dark: false
            }
            NumberAnimation { target: mist; property: "t"; from: 0; to: 1; duration: 9000; running: true; onStarted: Sounds.play("rustle", 0.7, 0.4); onFinished: visits.over() } // uilint: ok weather
        }
    }
}

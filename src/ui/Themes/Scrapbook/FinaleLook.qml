pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Finale control
    readonly property var show: control.show
    readonly property bool shown: control.shown
    readonly property bool dark: Theme.night
    readonly property var story: show.link && shown ? App.keepsakes.story(show.link) : ({})
    readonly property var six: {
        const own = (story.photos ?? []).slice(0, 6).reverse().map(one => ({ image: one.file, name: one.episode, at: one.taken * 1000 }))
        const all = show.shots ?? [], n = Math.min(6 - own.length, all.length), some = []
        for (let i = 0; i < n; ++i) some.push(all[n < 2 ? 0 : Math.round(i * (all.length - 1) / (n - 1))])
        return own.concat(some)
    }
    readonly property int rows: Math.ceil(six.length / 3)
    // the words come once the pictures lie
    property real wiped: 0
    SequentialAnimation {
        running: look.shown
        PauseAnimation { duration: Theme.dur(420) }
        NumberAnimation { target: look; property: "wiped"; from: 0; to: 1; duration: Theme.dur(260) }
    }

    ScrapPage { anchors.fill: parent }
    ScrapFoot { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: Ui.sp(100); paper: "library" }

    Item {
        readonly property real k: Math.min(1.25, look.width / Ui.sp(1378), look.height / Ui.sp(900))
        width: Ui.sp(1378)
        height: Ui.sp(900)
        x: (look.width - width * k) / 2
        y: Math.max(0, (look.height - height * k) / 2 - Ui.sp(6))
        scale: k
        transformOrigin: Item.TopLeft

        ScrapSlap {
            on: look.shown
            x: Ui.sp(92)
            y: Ui.sp(74)
            width: Ui.sp(404)
            height: Ui.sp(592)
            home: -1.3
            askew: 5
            big: 1.14
            pace: 220
            ScrapCut { anchors.fill: parent; color: Scenes.inks(look.dark).print; rest: [1, 3, 7, 14] }
            ScrapPoster { anchors { fill: parent; margins: Ui.sp(13) } decodeWidth: 720; source: look.show.cover ?? "" }
            ScrapSlap { on: look.shown; wait: 170; x: -Ui.sp(56); y: -Ui.sp(18); width: Ui.sp(104); height: Ui.sp(28); home: -42; ScrapTape { anchors.fill: parent; pattern: "asters" } }
            ScrapSlap { on: look.shown; wait: 230; x: parent.width - Ui.sp(48); y: -Ui.sp(18); width: Ui.sp(104); height: Ui.sp(28); home: 42; ScrapTape { anchors.fill: parent; pattern: "asters" } }
        }
        Repeater {
            model: look.six
            delegate: ScrapSlap {
                id: photo
                required property int index
                required property var modelData
                on: look.shown
                wait: 80 + index * 60
                x: Ui.sp(566 + (index % 3) * 262)
                y: Ui.sp(62 + Math.floor(index / 3) * 204)
                z: over.hovered ? 2 : 0
                width: Ui.sp(240)
                height: Ui.sp(182)
                home: over.hovered ? 0 : [-1.4, 0.9, -0.6, 1.1, -1, 1.3][index]
                askew: index % 2 ? 11 : -12
                Behavior on home { NumberAnimation { duration: Theme.dur(150); easing.type: Easing.OutCubic } }
                HoverHandler { id: over }
                ScrapCut { anchors.fill: parent; color: Scenes.inks(look.dark).print; rest: [1, 3, 7, 14]; raised: [2, 4, 12, 22]; lift: over.hovered ? 1 : 0 }
                Picture {
                    anchors { fill: parent; margins: Ui.sp(8); bottomMargin: Ui.sp(32) }
                    source: photo.modelData.image ?? ""
                    sourceSize.width: 480
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    antialiasing: true
                }
                Text {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Ui.sp(6) }
                    horizontalAlignment: Text.AlignHCenter
                    text: [photo.modelData.number > 0 ? "E" + photo.modelData.number : photo.modelData.name ?? "",
                           photo.modelData.at > 0 ? Ui.dateText(new Date(photo.modelData.at), "day") : ""].filter(part => part !== "").join(" · ")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: "#352c24"
                    font.pixelSize: Ui.tp(Theme.bodySize)
                }
                ScrapSlap {
                    on: look.shown
                    wait: photo.wait + 130
                    x: Ui.sp([82, 96, 70, 100, 78, 90][photo.index])
                    y: -Ui.sp(15)
                    width: Ui.sp(70)
                    height: Ui.sp(20)
                    home: [-4, 3, 5, -3, 4, -5][photo.index]
                    ScrapTape { anchors.fill: parent; pattern: ["yellow", "blue", "pink", "mint", "cranes", "yellow"][photo.index] }
                }
            }
        }

        ScrapDates { id: dates; story: look.story }
        Column {
            x: Ui.sp(92)
            y: Ui.sp(688)
            width: Ui.sp(430)
            spacing: Ui.sp(6)
            opacity: look.wiped
            Repeater {
                model: [dates.when, dates.long_, dates.late].filter(line => line !== "")
                Text {
                    required property string modelData
                    width: parent.width
                    text: modelData
                    wrapMode: Text.Wrap
                    color: look.pal.soft
                    font.pixelSize: Ui.tp(18)
                }
            }
            ScrapWritten { width: parent.width; text: look.story.note ?? ""; lines: 3 }
        }

        ScrapSlap {
            on: look.shown
            wait: 420
            big: 2.2
            askew: 40
            home: 11
            x: Ui.sp(458)
            y: Ui.sp(40)
            width: Ui.sp(72)
            height: Ui.sp(70)
            ScrapPic { anchors { fill: parent; margins: -Ui.sp(2) } name: "star1"; dim: "tack" }
        }

        Column {
            id: words
            x: Ui.sp(566)
            y: Ui.sp([250, 300, 500][look.rows] ?? 500)
            width: Ui.sp(516)
            Item {
                width: parent.width * look.wiped
                height: title.height
                clip: look.wiped < 1
                Text {
                    id: title
                    width: words.width
                    text: look.show.title ?? ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: look.pal.text
                    font.pixelSize: Ui.tp(text.length > 26 ? 30 : 42)
                    Accessible.role: Accessible.Heading
                }
            }
            Text {
                topPadding: Ui.sp(8)
                bottomPadding: Ui.sp(14)
                width: parent.width
                text: look.control.sum
                visible: text !== ""
                color: look.pal.sub
                opacity: look.wiped
                font.pixelSize: Ui.tp(19)
                wrapMode: Text.Wrap
            }
            Row {
                id: points
                property int over: 0
                visible: look.control.services.length > 0
                x: -Ui.sp(7)
                spacing: Ui.sp(3)
                bottomPadding: Ui.sp(16)
                Repeater {
                    model: 10
                    delegate: ScoreMark {
                        id: prize
                        finale: look.control
                        readonly property bool lit: index < points.over
                        width: Ui.sp(46)
                        height: Ui.sp(64)
                        onHoveredChanged: points.over = hovered ? index + 1 : points.over === index + 1 ? 0 : points.over
                        background: ScrapSlap {
                            on: look.shown
                            wait: 650 + prize.index * 40
                            big: 1.8
                            askew: -14
                            pace: 150
                            Tinted {
                                x: Ui.sp(1)
                                width: Ui.sp(44)
                                height: Ui.sp(42)
                                source: "qrc:/App/resources/themes/scrapbook/star.webp"
                                ink: prize.lit ? "#c98806" : look.pal.sub
                                opacity: prize.lit ? 1 : 0.5
                                scale: prize.lit ? 1.1 : 1
                                Behavior on scale { NumberAnimation { duration: Theme.dur(120) } }
                            }
                            Text { y: Ui.sp(44); width: parent.width; horizontalAlignment: Text.AlignHCenter; text: prize.index + 1; color: prize.lit ? look.pal.bad : look.pal.sub; font.pixelSize: Ui.tp(Theme.captionSize) }
                        }
                        ScrapSlap {
                            on: prize.given
                            wait: prize.index * 42
                            pace: 190
                            big: 1.7
                            askew: 30
                            home: (prize.index * 37) % 24 - 12
                            x: -Ui.sp(1)
                            y: -Ui.sp(3)
                            width: Ui.sp(48)
                            height: Ui.sp(46)
                            ScrapPic { anchors.fill: parent; name: "star" + (prize.index % 3 + 1); dim: "tack" }
                        }
                        FocusRing { shown: prize.activeFocus }
                    }
                }
            }
            Row {
                spacing: Ui.sp(10)
                opacity: look.wiped
                AppButton {
                    visible: !!look.show.genre
                    iconName: "search"
                    text: qsTr("More like this")
                    onClicked: look.control.more()
                }
                AppButton {
                    secondary: true
                    iconName: "x"
                    text: qsTr("Close")
                    focus: true
                    onClicked: look.control.close()
                }
            }
        }
    }
}

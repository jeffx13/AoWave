pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: spread
    // what App.keepsakes.month(ago) gives
    required property var month
    property var done: []
    signal looked(var show)

    readonly property date first: new Date((month.from ?? "1970-01-01") + "T00:00:00")
    readonly property int hand: (first.getFullYear() * 12 + first.getMonth()) % 3
    readonly property var shows: month.shows ?? []
    readonly property var photos: (month.photos ?? []).slice(-4)
    readonly property var stickers: (month.stickers ?? []).slice(0, 6)
    readonly property bool bare: (month.seconds ?? 0) <= 0 && photos.length === 0 && stickers.length === 0
    readonly property color pen: Theme.textPrimary
    readonly property int active: (month.days ?? []).filter(seconds => seconds > 0).length
    readonly property int best: (month.days ?? []).reduce((top, seconds, i, all) => seconds > all[top] ? i : top, 0)

    // x, y, width and turn of the covers, the one watched longest first
    readonly property var covers: [
        [[36, 166, 184, -3], [244, 180, 120, 2], [384, 164, 112, -2], [506, 184, 100, 3], [246, 372, 112, -2], [372, 356, 122, 2], [508, 366, 96, -3], [68, 446, 76, 4]],
        [[228, 160, 180, 1.5], [40, 176, 142, -4], [444, 178, 142, 3], [38, 392, 108, 3], [160, 402, 104, -3], [290, 420, 96, 2], [412, 398, 104, 4], [528, 412, 88, -2]],
        [[36, 160, 134, 3], [186, 176, 130, -3], [334, 162, 134, 2], [484, 178, 120, -3], [58, 374, 122, -2], [198, 386, 116, 3], [334, 372, 122, -3], [476, 382, 116, 2]]
    ][hand]
    readonly property var prints: [
        [[668, 34, 232, -3], [950, 58, 232, 2.5], [690, 210, 232, 2], [966, 232, 232, -2.5]],
        [[958, 36, 244, 3], [682, 64, 244, -2], [938, 214, 232, -2], [672, 236, 232, 2.5]],
        [[700, 38, 250, -1.5], [976, 92, 214, 4], [668, 232, 214, -4], [920, 240, 244, 1.5]]
    ][hand]

    width: Ui.sp(1280)
    height: Ui.sp(560)

    Rectangle { anchors.fill: parent; color: Theme.pal.paper }
    ScrapPic { anchors.fill: parent; name: Theme.night ? "black" : "stock"; lap: Qt.size(Ui.sp(480), Ui.sp(240)); opacity: Theme.night ? 0.8 : 0.55 }
    Rectangle {
        x: parent.width / 2 - width / 2
        width: Ui.sp(84)
        height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#00000000" }
            GradientStop { position: 0.47; color: "#33201408" }
            GradientStop { position: 0.5; color: "#55201408" }
            GradientStop { position: 0.53; color: Theme.night ? "#0cffffff" : "#26ffffff" }
            GradientStop { position: 1; color: "#00000000" }
        }
    }

    Column {
        id: heading
        x: Ui.sp(40)
        y: Ui.sp(26)
        width: Ui.sp(560)
        spacing: Ui.sp(4)
        // the covers below stand where they are, at any text size
        transformOrigin: Item.TopLeft
        scale: Math.min(1, Ui.sp(128) / Math.max(1, height))
        Text {
            text: Ui.dateText(spread.first, "month")
            color: spread.pen
            font.pixelSize: Ui.tp(42)
            Accessible.role: Accessible.Heading
        }
        Text {
            visible: !spread.bare
            text: [Ui.spanText(spread.month.seconds ?? 0),
                   (spread.month.episodes ?? 0) === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(spread.month.episodes ?? 0),
                   spread.active === 1 ? qsTr("1 day") : qsTr("%1 days").arg(spread.active)].join(" · ")
            color: Theme.pal.soft
            font.pixelSize: Ui.tp(23)
        }
        Text {
            visible: (spread.month.seconds ?? 0) > 0 && spread.active > 1
            text: qsTr("Longest day: %1, %2").arg(Ui.dateText(new Date(spread.first.getFullYear(), spread.first.getMonth(), 1 + spread.best), "day"))
                  .arg(Ui.spanText(spread.month.days?.[spread.best] ?? 0))
            color: Theme.pal.sub
            font.pixelSize: Ui.tp(17)
        }
        Text {
            visible: spread.bare
            topPadding: Ui.sp(150)
            width: parent.width
            text: qsTr("Nothing watched this month")
            horizontalAlignment: Text.AlignHCenter
            color: Theme.pal.sub
            font.pixelSize: Ui.tp(22)
        }
    }
    ScrapFlower { visible: spread.bare; x: Ui.sp(860); y: Ui.sp(130); high: Ui.sp(300); kind: ["poppy", "larkspur", "lace"][spread.hand]; rotation: 8 }

    // the longest watched comes first, so that it lies under the others
    Repeater {
        model: spread.shows.slice(0, 8)
        Item {
            id: cover
            required property int index
            required property var modelData
            readonly property var at: spread.covers[index]
            readonly property bool finished: spread.done.includes(modelData.link)
            x: Ui.sp(at[0])
            y: Ui.sp(at[1])
            z: over.containsMouse ? 3 : 0
            width: Ui.sp(at[2])
            height: Math.round(width * 1.42)
            rotation: over.containsMouse ? 0 : at[3]
            scale: over.containsMouse ? 1.07 : 1
            Behavior on rotation { NumberAnimation { duration: Theme.dur(140) } }
            Behavior on scale { NumberAnimation { duration: Theme.dur(140) } }
            ScrapCut { anchors.fill: parent; color: "#fffdf6"; rest: [1, 2, 4, 10] }
            ScrapPoster { anchors { fill: parent; margins: Ui.sp(5); bottomMargin: cover.finished ? Ui.sp(30) : Ui.sp(5) } decodeWidth: 360; source: cover.modelData.cover ?? "" }
            ScrapTape { visible: cover.index % 3 === spread.hand; x: parent.width * 0.26; y: -Ui.sp(13); width: parent.width * 0.48; height: Ui.sp(16); rotation: -3; pattern: ["yellow", "pink", "blue", "mint"][cover.index % 4] }
            ScrapPic { visible: cover.finished; x: (parent.width - width) / 2; y: parent.height - height + Ui.sp(6); width: Ui.sp(34); height: Ui.sp(33); rotation: 12; name: "star" + (cover.index % 3 + 1); dim: "tack" }
            MouseArea {
                id: over
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.Button
                Accessible.name: cover.modelData.title
                Accessible.onPressAction: spread.looked(cover.modelData)
                onClicked: spread.looked(cover.modelData)
            }
            Loader {
                active: over.containsMouse
                sourceComponent: AppToolTip { parent: cover; text: cover.modelData.title + " · " + Ui.spanText(cover.modelData.seconds); visible: true }
            }
        }
    }

    Repeater {
        model: spread.photos
        ScrapPrint {
            id: print_
            required property int index
            required property var modelData
            readonly property var at: spread.prints[index]
            x: Ui.sp(at[0])
            y: Ui.sp(at[1])
            width: Ui.sp(at[2])
            rotation: at[3]
            source: modelData.file
            caption: [modelData.episode, Ui.dateText(new Date(modelData.taken * 1000), "day")].filter(part => !!part).join(" · ")
            ScrapTape { x: parent.width * 0.33; y: -Ui.sp(12); width: parent.width * 0.34; height: Ui.sp(18); rotation: [3, -4, 2, -2][print_.index]; pattern: ["mint", "yellow", "pink", "blue"][print_.index] }
        }
    }

    Repeater {
        model: spread.shows.slice(0, 3)
        Item {
            id: ticket
            required property int index
            required property var modelData
            x: Ui.sp(668 + [6, 0, 14][index])
            y: Ui.sp((spread.photos.length > 0 ? 398 : 120) + index * 52)
            width: Ui.sp(320)
            height: Ui.sp(50)
            rotation: [-1.6, 1, -0.6][index]
            ScrapTicket {
                anchors.fill: parent
                pattern: ["red", "blue", "gold"][(ticket.index + spread.hand) % 3]
            }
            ScrapPoster {
                x: Ui.sp(20)
                y: Ui.sp(5)
                width: Ui.sp(38)
                height: parent.height - Ui.sp(10)
                decodeWidth: 120
                source: ticket.modelData.cover ?? ""
                rotation: [-4, 3, -2][ticket.index]
            }
            Column {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Ui.sp(90); rightMargin: Ui.sp(10) }
                Text {
                    width: parent.width
                    text: ticket.modelData.title
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Theme.night ? "#f1e5cf" : "#30271f"
                    font.pixelSize: Ui.tp(15)
                }
                Text {
                    text: ticket.modelData.episodes === 1 ? qsTr("1 episode") : ticket.modelData.episodes > 1 ? qsTr("%1 episodes").arg(ticket.modelData.episodes) : Ui.spanText(ticket.modelData.seconds)
                    color: Theme.night ? "#d3c6b0" : "#5d4f3b"
                    font.pixelSize: Ui.tp(15)
                }
            }
        }
    }

    Repeater {
        model: spread.stickers
        ScrapSticker {
            id: stuck
            required property int index
            required property var modelData
            readonly property var at: spread.photos.length > 0
                ? [[1010, 400], [1110, 420], [1190, 386], [1040, 478], [1146, 488], [1210, 466]][index]
                : [[1080, 120], [1020, 300], [1160, 260], [1100, 420], [1190, 130], [1200, 440]][index]
            sticker: modelData
            size: 0.72
            x: Ui.sp(at[0]) - width / 2 + Ui.sp(20)
            y: Ui.sp(at[1]) - height / 2
            rotation: [-9, 7, -4, 11, -6, 5][(index + spread.hand) % 6]
            HoverHandler { id: pointed }
            Loader {
                active: pointed.hovered
                sourceComponent: AppToolTip { parent: stuck; text: stuck.words + " · " + stuck.day; visible: true }
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import App

Rectangle {
    id: head
    // how far the name has come down, 1 when it stands
    property real landed: 1
    // the title bar takes presses on the top strip, so anything pressable stands below it
    height: Ui.barHeight + Ui.sp(40)
    color: Theme.night ? "#e5c900" : "#ffe200"

    property int read: Number(App.settings.value("manga/read", 0))
    property int newest: App.keepsakes.issues()
    function count() {
        newest = App.keepsakes.issues()
        read = Number(App.settings.value("manga/read", 0))
    }
    onVisibleChanged: count()
    Connections { target: Ui; function onPageChanged() { head.count() } }
    function open(special) {
        books.active = true
        const reader = books.item as MangaReader
        if (special) reader.openSpecial()
        else reader.open(head.newest)
    }
    Loader {
        id: books
        active: false
        sourceComponent: MangaReader { onOpenedChanged: if (!opened) head.count() }
    }

    function under(from, to) { return Ui.playsUntil > 0 && to + Ui.sp(8) > Ui.playsFrom && from - Ui.sp(8) < Ui.playsUntil }

    MangaSky { anchors.fill: parent; ink: "#1b1718" }
    MangaPasser { anchors.fill: parent }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: "#1b1718" }

    Picture {
        id: name
        // aside for the bar of what plays, as far as back and forward let it
        x: head.under(Ui.sp(96), Ui.sp(96) + width) ? Math.max(Ui.sp(84), Math.min(Ui.sp(96), Ui.playsFrom - Ui.sp(8) - width)) : Ui.sp(96)
        anchors.verticalCenter: parent.verticalCenter
        height: Ui.sp(64)
        width: height * 640 / 212
        source: "qrc:/App/resources/themes/manga/logo.webp"
        asynchronous: true
        mipmap: true
        scale: 1.3 - 0.3 * head.landed
        // an open issue begins below the title bar, and would cut it in two
        opacity: (books.item as MangaReader)?.opened ? 0 : Math.min(1, head.landed * 2)
        Accessible.role: Accessible.Heading
        Accessible.name: qsTr("Browse")
    }

    // a ground for the words, so that what falls does not cross them
    Rectangle { visible: day.visible; opacity: day.opacity; x: day.x - Ui.sp(6); y: day.height / 2 - height / 2; width: day.implicitWidth + Ui.sp(12); height: Ui.sp(24); color: head.color }
    Text {
        id: day
        readonly property real beside: Ui.playsFrom - Ui.sp(8) - implicitWidth
        readonly property bool covered: head.under(line.x, line.x + implicitWidth)
        readonly property bool fits: !covered || beside >= name.x + name.width + Ui.sp(6)
        x: covered && fits ? beside : line.x
        opacity: fits ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
        height: Ui.barHeight
        verticalAlignment: Text.AlignVCenter
        visible: head.width - Ui.sp(200) - x >= implicitWidth
        text: Ui.dateText(Theme.now, "dayLong")
        color: "#1b1718"
        font.pixelSize: Ui.tp(16)
    }
    Row {
        id: line
        x: Ui.sp(306)
        y: Ui.barHeight
        height: parent.height - y - 3
        spacing: Ui.sp(16)
        // short of room, what is new is the first to go
        readonly property real room: head.width - Ui.sp(12) - x
        readonly property real must: issue.width + (special.visible ? special.width + spacing : 0) + (cliff.visible ? cliff.width + spacing : 0)
        readonly property real news: Ui.newEpisodeShows > 0 ? fresh.implicitWidth + spacing : 0

        Item {
            id: issue
            anchors.verticalCenter: parent.verticalCenter
            width: !number.visible ? first.width : number.width + (flag.visible ? flag.width - Ui.sp(6) : 0)
            height: parent.height
            AppButton {
                id: number
                visible: head.newest > 0
                anchors.verticalCenter: parent.verticalCenter
                compact: true
                secondary: true
                iconName: "details"
                text: qsTr("No. %1").arg(head.newest)
                onClicked: head.open(false)
                Tip { visible: number.hovered && !(books.item as MangaReader)?.opened; text: qsTr("Read this week's magazine") }
            }
            MangaLabel {
                id: first
                visible: head.newest <= 0
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("No. %1").arg(1)
                size: 16
                pad: 10
                rotation: -2
                HoverHandler { id: overFirst }
                Tip { visible: overFirst.hovered; text: qsTr("The first issue comes out next Monday") }
            }
            MangaBurst {
                id: flag
                visible: head.newest > head.read
                x: number.width - Ui.sp(6)
                y: (parent.height - height) / 2
                width: Ui.sp(42)
                height: Ui.sp(34)
                size: 15
                text: qsTr("New")
                rays: 11
            }
        }
        MangaDay { id: today }
        AppButton {
            id: special
            visible: today.name !== ""
            anchors.verticalCenter: parent.verticalCenter
            compact: true
            iconName: "details"
            text: today.name
            onClicked: head.open(true)
            Tip { visible: special.hovered && !(books.item as MangaReader)?.opened; text: qsTr("Your year in shows, and what to watch over the holidays") }
        }
        AppButton {
            id: fresh
            visible: Ui.newEpisodeShows > 0 && line.must + line.news <= line.room
            anchors.verticalCenter: parent.verticalCenter
            compact: true
            secondary: true
            iconName: "library"
            text: Ui.newEpisodeShows === 1 ? qsTr("1 show with new episodes") : qsTr("%1 shows with new episodes").arg(Ui.newEpisodeShows)
            onClicked: Ui.gotoPage(MainWindow.Library)
            Tip { visible: fresh.hovered; text: qsTr("Open Library") }
        }
        MangaTsuzuku { id: cliff; anchors.verticalCenter: parent.verticalCenter }
    }
}

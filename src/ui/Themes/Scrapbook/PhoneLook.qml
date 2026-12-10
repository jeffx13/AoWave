pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool dark: Theme.night
    ink: dark ? "#f1e5cf" : "#33291f"
    inset: letter.wide ? Ui.sp(430) : 0
    draws: letter.wide
    // only a sync started by hand, under the pointer, posts the letter
    readonly property bool posting: control.busy === true
    onPostingChanged: if (posting && over.hovered && control.linked && !Theme.reduceMotion) post.restart()
    HoverHandler { id: over; target: null }
    SequentialAnimation {
        id: post
        NumberAnimation { target: cancel; property: "scale"; from: 1.6; to: 1; duration: 170; easing.type: Easing.InQuad } // uilint: ok not under Reduce motion
        PauseAnimation { duration: 90 } // uilint: ok not under Reduce motion
        NumberAnimation { target: look; property: "drift"; to: Ui.sp(1500); duration: 380; easing.type: Easing.InQuad } // uilint: ok not under Reduce motion
        PropertyAction { target: look; property: "drift"; value: -Ui.sp(1300) }
        NumberAnimation { target: look; property: "drift"; to: 0; duration: 520; easing.type: Easing.OutCubic } // uilint: ok not under Reduce motion
    }
    Item {
        id: letter
        readonly property bool wide: look.width > Ui.sp(880)
        readonly property real band: Ui.sp(12)
        readonly property real lap: Ui.sp(192)
        anchors.fill: parent
        rotation: -0.3
        ScrapShade { anchors.fill: parent; fall: [1, 2, 5, 10] }
        ScrapPic { anchors.fill: parent; name: "airmail"; dim: "envelope"; lap: Qt.size(Ui.sp(320), Ui.sp(320)) }
        Repeater {
            model: 4
            ScrapPic {
                required property int index
                readonly property bool lies: index < 2
                x: index === 3 ? letter.width - width : 0
                y: index === 1 ? letter.height - height : 0
                width: lies ? letter.width : letter.band
                height: lies ? letter.band : letter.height
                name: "stripes"
                dim: "corner"
                lap: Qt.size(letter.lap, letter.lap)
                from: Qt.point(index === 3 ? letter.lap - letter.band : 0, index === 1 ? letter.lap - letter.band : 0)
            }
        }
        Text {
            visible: letter.wide && text !== ""
            anchors { right: parent.right; rightMargin: Ui.sp(300) }
            y: Ui.sp(60)
            rotation: -2
            text: look.control.when === "" ? "" : App.mangayomi.lastSync <= 0 ? look.control.when
                  : Ui.isNow(App.mangayomi.lastSync / 1000) ? qsTr("synced just now") : qsTr("synced %1").arg(look.control.when)
            color: look.ink
            font.pixelSize: Ui.tp(Theme.headingSize)
        }
        Item {
            visible: letter.wide
            anchors { right: parent.right; rightMargin: Ui.sp(34) }
            y: Ui.sp(24)
            width: Ui.sp(78)
            height: Ui.sp(92)
            ScrapPic { anchors { fill: parent; margins: -Ui.sp(2.5) } rotation: 3; name: "stamp"; dim: "box" }
            Item {
                id: cancel
                visible: look.control.linked
                x: -Ui.sp(86)
                y: Ui.sp(6)
                width: Ui.sp(150)
                height: Ui.sp(106)
                SequentialAnimation {
                    running: look.posting && !post.running && Theme.alive && !Theme.reduceMotion
                    loops: Animation.Infinite
                    onStopped: cancel.scale = 1
                    NumberAnimation { target: cancel; property: "scale"; to: 1.12; duration: 420; easing.type: Easing.InOutQuad } // uilint: ok only while it syncs
                    NumberAnimation { target: cancel; property: "scale"; to: 1; duration: 110; easing.type: Easing.InQuad } // uilint: ok only while it syncs
                    PauseAnimation { duration: 500 }
                }
                Tinted { anchors.fill: parent; source: "qrc:/App/resources/themes/scrapbook/postmark.webp"; ink: look.dark ? "#c8e8dccb" : "#d22b2422" }
                Text {
                    x: Ui.sp(38) * 1.153 - width / 2
                    y: Ui.sp(46) * 1.153 - height / 2
                    text: Qt.formatDate(App.mangayomi.lastSync > 0 ? new Date(App.mangayomi.lastSync) : Theme.now, "dd.MM.yy")
                    color: look.dark ? "#e8dccb" : "#2b2422"
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id: badge

    property int count: 0
    property int cap: 99
    // of new episodes, for which a theme may have a sign of its own
    property bool news: false
    readonly property string picture: news ? Theme.look.badge.news : Theme.look.badge.picture
    property color tint: news ? Theme.pal.newsBadge : Theme.pal.badge
    property color inkColor: news ? Theme.pal.newsBadgeInk : Theme.pal.badgeInk
    property color rim: "transparent"
    // a reused delegate changes key and count together, so only a same-key rise pulses
    property string key: ""
    property int seen: 0
    property string seenKey: ""

    property string sign: ""
    readonly property string text: sign + (count > cap ? cap + "+" : count)
    readonly property bool drawn: Theme.look.badge.drawn

    readonly property bool busy: (made.item as Inside)?.busy ?? false
    visible: count > 0 || busy
    implicitHeight: Ui.sp(21)
    implicitWidth: Math.max(height, ((made.item as Inside)?.wide ?? 0) + Math.round(height * 0.5))
    radius: height / 2
    color: picture !== "" || drawn ? "transparent" : tint
    border { width: rim.a > 0 && !drawn ? 1.5 : 0; color: rim }
    Accessible.role: Accessible.StaticText
    Accessible.name: text

    onCountChanged: { if (count > 0) counted = true; Qt.callLater(settle) }
    onKeyChanged: Qt.callLater(settle)
    function settle() {
        if (key === seenKey && count > seen && !Theme.reduceMotion) (made.item as Inside)?.pulse()
        seen = count
        seenKey = key
    }

    component Inside: Item {
        readonly property bool busy: (own.item as Skinned)?.skin?.busy ?? false
        readonly property real wide: countText.implicitWidth
        function pulse() { beat.restart() }
        Loader { id: own; anchors.fill: parent; active: badge.drawn; sourceComponent: Skinned { part: "Badge"; control: badge } }
        Loader {
            anchors { fill: parent; margins: badge.news ? -Math.round(badge.height * Theme.look.badge.newsOut) : 0 }
            active: badge.picture !== "" && badge.visible
            sourceComponent: Tinted { source: Theme.art(badge.picture); ink: badge.tint }
        }
        Text {
            id: countText
            visible: !badge.drawn
            anchors.centerIn: parent
            text: badge.text
            color: badge.inkColor
            font.pixelSize: Math.max(Math.round(badge.height * 0.7), Ui.tp(Theme.captionSize))
        }
        SequentialAnimation {
            id: beat
            NumberAnimation { target: badge; property: "scale"; to: 1.25; duration: Theme.dur(120); easing.type: Easing.OutCubic }
            NumberAnimation { target: badge; property: "scale"; to: 1.0; duration: Theme.dur(200); easing.type: Easing.OutCubic }
        }
    }
    // most count nothing; one that has counted stays, for its last bubble
    property bool counted: false
    Loader { id: made; anchors.fill: parent; active: badge.counted; sourceComponent: Inside {} }
}

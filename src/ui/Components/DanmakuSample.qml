pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: sample
    Place.over: true
    readonly property var set: App.settings
    // the measures of DanmakuAss, on a picture 1080 lines high
    readonly property real unit: height / 1080
    readonly property real letter: 48 * set.danmakuFontScale / 100 * unit
    readonly property real lane: letter * 1.15
    readonly property real crossing: 1000 / set.danmakuSpeed
    readonly property bool spoken: clock % 9 > 4.5
    readonly property real share: Math.min(set.danmakuArea, spoken && set.danmakuAvoidSubs ? 85 : 100) / 100
    readonly property int lanes: Math.max(1, Math.floor((height * share - 4 * unit) / lane))
    readonly property int perLane: Math.max(1, Math.round(1 + width / (8 * letter)))
    readonly property int above: !set.danmakuBlockTop && lanes > 2 ? 1 : 0
    readonly property int free: lanes - above - (!set.danmakuBlockBottom && lanes > 2 ? 1 : 0)
    readonly property int room: free * perLane
    readonly property int most: set.danmakuAtOnce > 0 ? Math.min(set.danmakuAtOnce, room) : room
    readonly property var words: ["前方高能", "哈哈哈哈哈", "好美", "泪目", "这画质绝了", "名场面", "かわいい", "来了来了", "神回", "太帅了", "第一次看", "ㅋㅋㅋㅋ", "音乐响起", "so good", "2333333", "弹幕护体"]
    readonly property var inks: ["#ffe45c", "#7fd6ff", "#ff9ec4", "#9df29a"] // uilint: ok colours of a video, whatever the theme
    // a little way in, so one that stands still is full of them
    property real clock: 7
    // a prime the lanes do not divide by, so few comments spread over all of them
    readonly property int stride: [7, 5, 3].find(step => free % step > 0) ?? 1
    function spot(i) { return above + i * stride % free }
    function part(x) { return x - Math.floor(x) }

    implicitHeight: width * 9 / 16
    clip: true
    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Danmaku with these settings")

    FrameAnimation {
        running: sample.visible && Theme.alive && !Theme.reduceMotion && sample.set.danmakuEnabled
        onTriggered: sample.clock += Math.min(0.1, frameTime)
    }

    component Comment: Text {
        id: comment
        property int nth: 0
        textFormat: Text.PlainText
        color: !sample.set.danmakuBlockColour && nth % 5 === 0 ? sample.inks[nth % sample.inks.length] : "#ffffff" // uilint: ok colours of a video, whatever the theme
        font { family: sample.set.danmakuFont; pixelSize: Math.max(1, sample.letter); bold: sample.set.danmakuBold }
        style: sample.set.danmakuOutline > 0 ? Text.Outline : Text.Normal
        styleColor: "#d0000000" // uilint: ok colours of a video, whatever the theme
        Loader {
            z: -1
            active: sample.set.danmakuOutline === 2
            sourceComponent: Text {
                x: Math.max(1, 3 * sample.unit)
                y: x
                text: comment.text
                textFormat: Text.PlainText
                font: comment.font
                color: "#90000000" // uilint: ok colours of a video, whatever the theme
            }
        }
    }

    Picture { anchors.fill: parent; source: "qrc:/App/resources/themes/" + Theme.look.name + "/theme.webp"; fillMode: Image.PreserveAspectCrop }
    Rectangle { anchors.fill: parent; color: "#66000000" } // uilint: ok colours of a video, whatever the theme

    Item {
        anchors.fill: parent
        visible: sample.set.danmakuEnabled
        opacity: sample.set.danmakuOpacity / 100

        Repeater {
            model: sample.set.danmakuBlockScroll ? 0 : sample.most
            Comment {
                required property int index
                readonly property int row: sample.spot(index)
                readonly property real gone: sample.clock / sample.crossing + Math.floor(index / sample.free) / sample.perLane + sample.part(row * 0.618)
                nth: index * 3 + Math.floor(gone)
                text: sample.words[(index * 5 + Math.floor(gone) * 3) % sample.words.length]
                x: sample.width - sample.part(gone) * (sample.width + width)
                y: 4 * sample.unit + row * sample.lane
            }
        }
        Comment {
            visible: !sample.set.danmakuBlockTop && sample.clock % 8 < 5
            anchors.horizontalCenter: parent.horizontalCenter
            y: 4 * sample.unit
            nth: 5
            text: "字幕组辛苦了"
        }
        Comment {
            visible: !sample.set.danmakuBlockBottom && (sample.clock + 4) % 8 < 5
            anchors.horizontalCenter: parent.horizontalCenter
            y: 4 * sample.unit + (sample.lanes - 1) * sample.lane
            nth: 10
            text: "完结撒花"
        }
        Comment {
            visible: !sample.set.danmakuBlockSpecial
            x: parent.width * 0.68
            y: parent.height * 0.3
            rotation: -14
            opacity: Math.max(0, Math.sin(sample.clock * 0.9))
            nth: 15
            text: "★ 名场面 ★"
        }
    }
    Text {
        visible: sample.spoken
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 36 * sample.unit }
        text: qsTr("A subtitle stands here.")
        color: "#ffffff" // uilint: ok colours of a video, whatever the theme
        style: Text.Outline
        styleColor: "#e0000000" // uilint: ok colours of a video, whatever the theme
        font.pixelSize: Math.max(12, 58 * sample.unit)
    }
}

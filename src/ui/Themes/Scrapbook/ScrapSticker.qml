pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: one
    // as App.keepsakes.stickers has it
    required property var sticker
    readonly property string kind: sticker?.kind ?? "first"
    readonly property string art: {
        const why = Number(sticker?.why ?? 0)
        if (kind === "episodes" && why >= 50) return why >= 100 ? "episodes-100" : "episodes-50"
        return kind === "streak" && why >= 30 ? "streak-30" : kind
    }
    readonly property var cut: ({ season: [86, 118], ten: [96, 92], episodes: [106, 105], "episodes-50": [106, 105], "episodes-100": [124, 86],
                                  night: [100, 99], dawn: [134, 84], spree: [100, 101], streak: [82, 128], "streak-30": [108, 100], first: [76, 130] })[art] ?? [96, 96]
    property real size: 1
    property real fold: Math.min(width, height) * 0.1
    property vector2d way: Qt.vector2d(-0.707, 0.707)
    property real lift: 0
    property bool ghost: false
    property bool dark: Theme.night
    readonly property string words: ({
        season: sticker?.title ? qsTr("Finished %1").arg(sticker.title) : qsTr("Finished a show"),
        ten: sticker?.title ? qsTr("A 10 for %1").arg(sticker.title) : qsTr("A score of 10"),
        episodes: qsTr("%1 episodes watched").arg(sticker?.why ?? ""),
        night: qsTr("Watched at 3 in the morning"),
        dawn: qsTr("Watched at dawn"),
        spree: qsTr("10 episodes in one day"),
        streak: qsTr("%1 days in a row").arg(sticker?.why ?? ""),
        first: qsTr("The first episode")
    })[kind] ?? ""
    readonly property string day: new Date((sticker?.at ?? 0) * 1000).toLocaleDateString(Qt.locale(), Locale.ShortFormat)
    readonly property string label: ({ episodes: String(sticker?.why ?? ""), streak: qsTr("%1 days").arg(sticker?.why ?? ""), night: "3:00",
                                       dawn: qsTr("Dawn"), spree: qsTr("10 a day"), first: qsTr("My first"), ten: "10" })[kind] ?? ""

    width: Math.round(Ui.sp(cut[0]) * size)
    height: Math.round(Ui.sp(cut[1]) * size)

    Item {
        id: face
        width: one.width
        height: one.height
        Picture {
            visible: one.art !== "season"
            anchors.fill: parent
            source: one.art !== "season" ? "qrc:/App/resources/themes/scrapbook/sticker-" + one.art + ".webp" : ""
            mipmap: true
        }
        Loader {
            anchors.fill: parent
            active: one.art === "season"
            sourceComponent: ShaderEffect {
                readonly property real there: cover.status === Image.Ready ? 1 : 0
                readonly property size crop: {
                    const have = cover.implicitWidth / Math.max(1, cover.implicitHeight), want = (width * 0.854) / Math.max(1, height * 0.894)
                    return have > want ? Qt.size(want / have, 1) : Qt.size(1, have / want)
                }
                property Image die: Picture { source: "qrc:/App/resources/themes/scrapbook/die-season.webp"; mipmap: true }
                property Image cover: Picture { source: one.sticker?.cover ?? ""; asynchronous: true; mipmap: true; sourceSize.width: 260 }
                visible: die.status === Image.Ready
                fragmentShader: "qrc:/App/src/ui/shaders/scrapbook_die.frag.qsb"
            }
        }
        Rectangle {
            visible: one.label !== ""
            anchors { horizontalCenter: parent.horizontalCenter; horizontalCenterOffset: one.width * 0.06; bottom: parent.bottom; bottomMargin: one.height * 0.05 }
            width: tag.implicitWidth + Ui.sp(14)
            height: tag.implicitHeight + Ui.sp(2)
            rotation: -4
            antialiasing: true
            color: "#fffdf6"
            border { width: 1; color: "#40352c24" }
            Text {
                id: tag
                anchors.centerIn: parent
                text: one.label
                color: "#2c231b"
                font.pixelSize: Math.round(Ui.tp(15) * one.size)
            }
        }
    }
    ShaderEffectSource {
        id: flat
        sourceItem: face
        hideSource: true
        mipmap: true
        textureSize: Qt.size(one.width * 2, one.height * 2)
    }
    ShaderEffect {
        readonly property real pad: Math.round(Math.max(one.width, one.height) * 0.42)
        readonly property real fold: one.fold
        readonly property real roll: Math.max(3, Math.min(one.width, one.height) * 0.055)
        readonly property real lift: one.lift
        readonly property real oval: ["night", "spree", "streak", "episodes"].includes(one.kind) ? 1 : 0
        readonly property real ghost: one.ghost ? 1 : 0
        readonly property real dark: one.dark ? 1 : 0
        readonly property size size: Qt.size(one.width, one.height)
        readonly property vector2d way: one.way.normalized()
        property var source: flat
        anchors { fill: parent; margins: -pad }
        fragmentShader: "qrc:/App/src/ui/shaders/scrapbook_peel.frag.qsb"
    }
}

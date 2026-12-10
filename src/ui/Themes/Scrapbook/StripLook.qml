pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property ContinueStrip control
    readonly property ContinueStrip strip: control
    readonly property bool dark: Theme.night
    readonly property var inks: Scenes.inks(dark)
    readonly property real from: Ui.sp(640)
    readonly property real free: width - (feast.up ? feast.width + Ui.sp(24) : 0)
    readonly property int beside: Math.max(0, Math.min(3, strip.rows.length - 1, Math.floor((free - Ui.sp(840)) / Ui.sp(146)) + 1))
    readonly property real gap: Math.min(Ui.sp(170), (free - Ui.sp(844)) / Math.max(1, beside - 1))

    Item {
        id: torn
        x: Ui.sp(26)
        y: Ui.sp(40)
        width: Math.min(Ui.sp(604), look.width - Ui.sp(52))
        height: Ui.sp(196)
        ScrapShade { anchors { fill: parent; margins: Ui.sp(5); bottomMargin: Ui.sp(24); rightMargin: Ui.sp(26) } fall: [1, 3, 5, 14] }
        ScrapMat { anchors.fill: parent; halo: look.dark ? 0.35 : 0 }
        ScrapTape { x: parent.width - Ui.sp(60); y: -Ui.sp(2); width: Ui.sp(74); height: Ui.sp(22); rotation: 41; pattern: "asters" }
        ShowItem {
            id: cover
            x: Ui.sp(20)
            y: -Ui.sp(9)
            aspectRatio: image.shape || 1.42
            width: Math.round(Ui.sp(181) / aspectRatio)
            named: false
            showPlayAction: false
            showAddAction: false
            showTitle: look.strip.last.title
            showCover: look.strip.last.cover
            onImageClicked: mouse => mouse.button === Qt.RightButton ? look.strip.openMenu(look.strip.last, null) : look.strip.details(look.strip.last)
        }
        Column {
            x: cover.x + cover.width + Ui.sp(24)
            y: Ui.sp(17)
            width: parent.width - x - Ui.sp(34)
            Text { text: qsTr("Continue watching"); color: look.inks.sub; font.pixelSize: Ui.tp(Theme.metadataSize) }
            Text {
                width: Math.min(implicitWidth, parent.width)
                topPadding: Ui.sp(4)
                bottomPadding: Ui.sp(4)
                text: look.strip.last.title
                color: look.pal.text
                font.pixelSize: Ui.tp(30)
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Ui.tp(21)
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
            }
            ContinueStrip.Place { width: parent.width; show: look.strip.last; ink: look.pal.text }
            // its room stays, so that the buttons stand still from one show to the next
            Item {
                opacity: look.strip.last.watchState === "resume" ? 1 : 0
                width: Math.min(Ui.sp(330), parent.width)
                height: Ui.sp(34)
                ProgressLine { id: line; y: Ui.sp(9); width: parent.width; height: Ui.sp(12); progress: look.strip.last.episodeProgress }
                ScrapRibbon { x: line.width * line.share - width / 2; y: Ui.sp(8); height: Ui.sp(21) }
            }
            Row {
                spacing: Ui.sp(10)
                AppButton {
                    iconName: "play"
                    text: Ui.resumeLabel(look.strip.last)
                    onClicked: Ui.playHistory(look.strip.last)
                    onActiveFocusChanged: if (activeFocus) look.strip.reached()
                }
                AppButton {
                    visible: Ui.hasDetails(look.strip.last.provider)
                    secondary: true
                    iconName: "details"
                    text: qsTr("Details")
                    onClicked: look.strip.details(look.strip.last)
                    onActiveFocusChanged: if (activeFocus) look.strip.reached()
                }
            }
        }
    }

    ScrapFeast { id: feast; x: look.width - width - Ui.sp(20); y: Ui.sp(46); wanted: x >= torn.x + torn.width + Ui.sp(8) }

    Item {
        id: line3
        visible: look.beside > 0
        anchors.fill: parent
        readonly property var hangs: {
            const P = [[look.from, Ui.sp(50)]]
            for (let i = 0; i < look.beside; ++i) P.push([Ui.sp(776) + i * look.gap, Ui.sp([58, 62, 55][i])])
            return P.concat([[Math.max(look.width + Ui.sp(26), Ui.sp(1404)), Ui.sp(36)]])
        }
        Repeater {
            model: Math.max(0, line3.hangs.length - 1)
            ScrapPic {
                required property int index
                readonly property var a: line3.hangs[index] ?? [0, 0]
                readonly property var b: line3.hangs[index + 1] ?? a
                x: a[0]
                y: a[1] - height / 2
                width: Math.hypot(b[0] - a[0], b[1] - a[1]) + 1
                height: Ui.sp(18)
                transformOrigin: Item.Left
                rotation: Math.atan2(b[1] - a[1], b[0] - a[0]) * 180 / Math.PI
                name: "rope"
                dim: "tack"
                lap: Qt.size(Ui.sp(122), height)
            }
        }
        ScrapPic { x: look.from - width / 2; y: Ui.sp(50) - height / 2; width: Ui.sp(37); height: width; name: "tack"; dim: "tack" }
        ScrapCut {
            readonly property bool covered: Ui.playsUntil > 0 && Ui.sp(656) + width + Ui.sp(8) > Ui.playsFrom && Ui.sp(656) - Ui.sp(8) < Ui.playsUntil
            readonly property bool fits: !covered || Ui.playsUntil + Ui.sp(12) + width <= look.width - Ui.sp(200)
            x: covered && fits ? Ui.playsUntil + Ui.sp(12) : Ui.sp(656)
            opacity: fits ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
            y: Ui.sp(14)
            width: also.implicitWidth + Ui.sp(26)
            height: Ui.sp(26)
            rotation: -3
            color: look.dark ? "#4a4036" : "#fffdf6"
            cut: [0, 0.04, 0.98, 0, 1, 0.96, 0.01, 1]
            rest: [1, 2, 1, 3]
            Text { id: also; anchors.centerIn: parent; text: qsTr("Also started"); color: look.dark ? "#f4ead9" : Scenes.tabInk; font.pixelSize: Ui.tp(Theme.metadataSize) }
        }
        Repeater {
            model: look.beside
            delegate: AbstractButton {
                id: photo
                required property int index
                readonly property var show: look.strip.rows[photo.index + 1] ?? look.strip.last
                readonly property var peg: line3.hangs[photo.index + 1] ?? [0, 0]
                readonly property real home: [-1.6, 1.2, -1.1][index]
                property real angle: home
                property real speed: 0
                x: peg[0] - width / 2
                y: peg[1] + Ui.sp(1)
                width: Ui.sp(134)
                height: Ui.sp(178)
                containmentMask: print_.poster
                focusPolicy: Qt.TabFocus
                hoverEnabled: true
                Accessible.name: [Ui.playLabel(show), show.title, Ui.episodeLine(show), Ui.stateLine(show)].filter(part => part !== "").join(", ")
                onClicked: Ui.playHistory(photo.show)
                onActiveFocusChanged: if (activeFocus) look.strip.reached()
                Keys.onPressed: event => {
                    if (Ui.isMenuKey(event)) { look.strip.openMenu(photo.show, photo); event.accepted = true }
                    else Ui.clickOnEnter(event, photo)
                }
                transform: Rotation { origin.x: photo.width / 2; origin.y: -Ui.sp(4); angle: photo.angle }

                FrameAnimation {
                    running: Math.abs(photo.speed) > 0.05 || Math.abs(photo.angle - photo.home) > 0.02
                    onTriggered: {
                        const dt = Math.min(0.05, frameTime)
                        photo.speed += (-(photo.angle - photo.home) * 34 - photo.speed * 1.2) * dt
                        photo.angle += photo.speed * dt
                        if (Math.abs(photo.speed) <= 0.05 && Math.abs(photo.angle - photo.home) <= 0.02) photo.angle = photo.home
                    }
                }

                background: ScrapCut {
                    color: look.inks.print
                    rest: [1, 2, 6, 10]
                    HoverHandler {
                        property real last: -1
                        onHoveredChanged: last = -1
                        onPointChanged: {
                            if (!hovered) return
                            const at = point.scenePosition.x
                            if (last >= 0 && !Theme.reduceMotion) photo.speed += Math.max(-46, Math.min(46, -(at - last) * 2.4))
                            last = at
                        }
                    }
                }
                contentItem: Item {
                    id: print_
                    readonly property Item poster: cover_
                    // room for three, two of them the name's
                    readonly property real line: Ui.tp(18)
                    ScrapPoster {
                        id: cover_
                        x: Ui.sp(6)
                        y: Ui.sp(17)
                        width: parent.width - Ui.sp(12)
                        height: name.y - y - Ui.sp(3)
                        decodeWidth: 240
                        source: photo.show.cover
                        MouseArea { anchors.fill: parent; acceptedButtons: Qt.RightButton; cursorShape: Qt.PointingHandCursor; onClicked: look.strip.openMenu(photo.show, null) }
                    }
                    Text {
                        id: name
                        y: photo.height - 3 * print_.line - Ui.sp(6)
                        width: parent.width
                        leftPadding: Ui.sp(4)
                        rightPadding: Ui.sp(4)
                        horizontalAlignment: Text.AlignHCenter
                        text: photo.show.title
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        color: "#352c24"
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        lineHeight: print_.line
                        lineHeightMode: Text.FixedHeight
                    }
                    Text {
                        y: name.y + name.height
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: Ui.episodeTag(photo.show) || Ui.playLabel(photo.show)
                        color: "#5d4f3b"
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        lineHeight: print_.line
                        lineHeightMode: Text.FixedHeight
                    }
                    ScrapPic { x: parent.width / 2 - Ui.sp(8.5); y: -Ui.sp(27); width: Ui.sp(12); height: Ui.sp(42); name: "peg"; dim: "tack" }
                }
                FocusRing { shown: photo.visualFocus }
                Loader {
                    active: photo.hovered || photo.visualFocus
                    sourceComponent: AppToolTip { parent: photo; text: photo.show.title; visible: true }
                }
            }
        }
    }
}

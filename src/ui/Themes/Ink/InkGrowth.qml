pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: growth
    required property PageTop page
    readonly property var view: page.view
    readonly property int total: App.show.episodeCount
    readonly property int seen: Math.min(total, App.show.watchedCount)
    // the highest it grows, which is no higher than the row of buttons
    readonly property real reach: Math.max(Ui.sp(60), Math.min(Ui.sp(200), page.free - Ui.sp(34)))
    // the middle of the empty paper it stands on, and how high that paper is empty
    property real spot: 0
    property real bare: 0
    // a shorter joint looks like a spring, so in a long show several episodes share one
    readonly property real most: Math.min(reach, Math.max(Ui.sp(60), bare - Ui.sp(40)))
    readonly property int tallest: Math.floor(most / Ui.sp(19))
    readonly property int joints: Math.min(total, Math.floor(tallest / 0.42))
    readonly property real grown: total > 0 ? joints * seen / total : 0
    readonly property var share: joints <= tallest ? [1] : joints <= tallest * 1.75 ? [0.56, 0.44] : [0.42, 0.33, 0.25]
    readonly property var holds: share.map((s, i) => i === share.length - 1 ? joints - share.slice(0, -1).reduce((a, b) => a + Math.round(joints * b), 0) : Math.round(joints * s))
    readonly property real unit: Math.min(Ui.sp(44), most / Math.max(1, holds[0]))

    // the widest stretch above the tabs with no word or control in it, nearest its usual place
    function settle() {
        // once scrolled, what stands there is out of the window, where it cannot be looked up
        if (!visible || !view || view.contentY - view.originY > 1) return
        const step = Ui.sp(50), rise = Ui.sp(22), usual = Ui.pageMargin + Ui.sp(968)
        // the trackers stand beside the show where there is room
        const beside = width - 2 * Ui.pageMargin >= Ui.sp(930) && page.sub !== "trackers"
        const last = width - Ui.pageMargin - (beside ? Ui.sp(300) : 0), high = []
        const first = Math.max(Ui.pageMargin, Math.min(Ui.pageMargin + Ui.sp(500), last - 6 * step))
        for (let x = first; x <= last; x += step) {
            let free = 0
            while (free < reach + Ui.sp(40) && App.emptyAt(growth, x, -free - rise / 2)) free += rise
            high.push(free)
        }
        let at = 0, best = 0
        for (let i = 0; i + 4 < high.length; ++i) {
            const low = Math.min(...high.slice(i, i + 5)), middle = first + (i + 2) * step
            if (low > best || low === best && Math.abs(middle - usual) < Math.abs(at - usual)) { best = low; at = middle }
        }
        spot = at
        bare = best
    }
    property real now: 0
    property bool settled: false
    Behavior on now { id: rise; NumberAnimation { duration: Theme.dur(growth.settled ? 620 : 900); easing.type: growth.settled ? Easing.OutBack : Easing.OutCubic } }
    function arrive() {
        if (!visible || total <= 0) return
        rise.enabled = false
        now = 0
        rise.enabled = true
        bare = 0
        settled = false
        sprouting = true
        laid.restart()
    }
    // it comes up once the page's words are laid out, and looks again when they move
    property bool sprouting: false
    Timer {
        id: laid
        interval: 300
        onTriggered: {
            growth.settle()
            if (!growth.sprouting) return
            growth.sprouting = false
            growth.now = Qt.binding(() => growth.grown)
            later.restart()
        }
    }
    onWidthChanged: laid.restart()
    Connections {
        target: growth.page
        function onLowerChanged() { laid.restart() }
        function onFreeChanged() { laid.restart() }
        function onSubChanged() { laid.restart() }
    }
    // a page that came back scrolled is measured once it is at its top
    Connections {
        target: growth.view
        function onAtYBeginningChanged() { if (growth.bare === 0 && growth.view.atYBeginning) laid.restart() }
    }
    Timer { id: later; interval: 1000; onTriggered: growth.settled = true }
    onVisibleChanged: arrive()
    Component.onCompleted: Qt.callLater(arrive)
    readonly property string link: App.show.link
    onLinkChanged: { settled = false; Qt.callLater(arrive) }
    Connections {
        target: App.show
        // the rest of the show's text arrives after its title
        function onShowChanged() { laid.restart() }
        function onArrivingChanged() { laid.restart() }
    }
    // another show's count may come before its link
    onSeenChanged: if (settled && visible && link === App.show.link) Sounds.play("rustle", 1.3, 0.5)
    onGrownChanged: if (total > 0 && seen >= total && visible) Secrets.find("i-bamboo")

    parent: view?.contentItem ?? null
    z: -1
    x: -(view?.x ?? 0)
    y: page.lower - Ui.sp(6)
    width: page.width
    height: 1
    opacity: bare >= Ui.sp(100) ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
    visible: total > 0

    Item {
        x: growth.spot
        Tinted {
            x: -Ui.sp(84)
            y: -Ui.sp(9)
            width: Ui.sp(178)
            height: Ui.sp(18)
            source: "qrc:/App/resources/themes/ink/dry-4.webp"
            ink: Theme.pal.text
            opacity: 0.65
        }
        Repeater {
            model: growth.holds.length
            Item {
                id: cane
                required property int index
                readonly property int most: growth.holds[index]
                readonly property int before: growth.holds.slice(0, index).reduce((a, b) => a + b, 0)
                readonly property real tall: Math.max(index === 0 ? Math.min(most, Ui.sp(58) / growth.unit) : 0, Math.min(most, growth.now - before))
                readonly property real wide: Ui.sp([22, 16, 13][index])
                x: Ui.sp([0, 44, -36][index])
                rotation: [1.5, 7, -6][index]
                Repeater {
                    model: cane.most
                    Item {
                        id: joint
                        required property int index
                        readonly property real part: Math.max(0, Math.min(1, cane.tall - index))
                        visible: part > 0
                        y: -(index * growth.unit) - height
                        width: cane.wide * (1 - 0.3 * index / Math.max(12, cane.most))
                        x: -width / 2
                        height: growth.unit * part
                        Tinted {
                            anchors.fill: parent
                            source: "qrc:/App/resources/themes/ink/stem-" + (1 + (joint.index + cane.index) % 4) + ".webp"
                            shape.sourceClipRect: Qt.rect(0, 96, 58, 84)
                            ink: Theme.pal.text
                        }
                        Tinted {
                            x: -Ui.sp(2)
                            y: -height / 2
                            width: parent.width + Ui.sp(4)
                            height: width * 0.4
                            source: "qrc:/App/resources/themes/ink/joint-" + (1 + (joint.index + cane.index) % 4) + ".webp"
                            ink: Theme.pal.text
                        }
                        Loader {
                            active: joint.index % 2 === 1 && joint.part > 0.6
                            sourceComponent: Tinted {
                                id: leaves
                                readonly property int side: (joint.index + cane.index * 2) % 4 === 1 ? 1 : -1
                                x: side > 0 ? joint.width - Ui.sp(5) : -width + Ui.sp(5)
                                y: -Ui.sp(14)
                                width: Ui.sp(40 + (joint.index * 29 + cane.index * 17) % 26) * (cane.index ? 0.8 : 1)
                                height: width * 228 / 300
                                source: "qrc:/App/resources/themes/ink/leaves-" + (side > 0 ? 1 : 2) + ".webp"
                                ink: Theme.pal.text
                                scale: Math.min(1, (joint.part - 0.6) * 2.5)
                                transformOrigin: side > 0 ? Item.TopLeft : Item.TopRight
                                rotation: side * -((joint.index * 7) % 16)
                            }
                        }
                    }
                }
                Item {
                    visible: cane.index === 0 || cane.tall > 0
                    y: -cane.tall * growth.unit
                    Repeater {
                        model: 2
                        Tinted {
                            required property int index
                            readonly property real k: (cane.tall > 1 ? 1 : 0.7) * (cane.index ? 0.8 : 1)
                            x: index ? -width + Ui.sp(5) : -Ui.sp(5)
                            y: -height * 0.55
                            width: Ui.sp(index ? 46 : 60) * k
                            height: width * 228 / 300
                            source: "qrc:/App/resources/themes/ink/leaves-" + (index ? 2 : 1) + ".webp"
                            ink: Theme.pal.text
                            rotation: index ? 34 : -28
                            transformOrigin: index ? Item.Right : Item.Left
                        }
                    }
                }
            }
        }
    }
}

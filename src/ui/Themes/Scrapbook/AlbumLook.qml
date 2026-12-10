pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    tall: all.implicitHeight
    // ago counts months back from this one
    property int ago: 0
    property int months: 0
    property var month: ({})
    property var finished: []
    readonly property var done: finished.map(one => one.link)
    // 0 to 1 while a leaf goes over, and which way
    property real turned: 0
    property int way: 1
    property bool turning: false
    property int wanted: 0

    function read() {
        months = App.keepsakes.months()
        ago = Math.min(ago, months)
        month = App.keepsakes.month(ago)
        finished = App.keepsakes.finished()
    }
    function leaf(by) {
        const to = Math.max(0, Math.min(months, ago + by))
        if (to === ago || turning) return
        if (to === months && months > 0) Secrets.find("s-first")
        if (Theme.reduceMotion) {
            ago = to
            return read()
        }
        wanted = to
        // an older month lies to the left, so it is the left leaf that goes over
        way = by > 0 ? -1 : 1
        turned = 0
        turning = true
        old.scheduleUpdate()
    }
    function save() { Ui.savePicture(page, qsTr("Album %1").arg(Ui.dateText(page.first, "month"))) }

    // a board made later, once what covered the page has gone, asks for it too
    function tell(shown) {
        Scenes.kept.statistics = shown
        if (Scenes.kept.board) Scenes.kept.board.statistics = shown
    }
    Component.onCompleted: {
        read()
        tell(visible)
    }
    Component.onDestruction: tell(false)
    onVisibleChanged: {
        if (visible) read()
        tell(visible)
    }
    Connections {
        target: App.library
        enabled: look.visible
        function onWatchTimeChanged() { Qt.callLater(look.read) }
    }
    Connections { target: App.keepsakes; enabled: look.visible; function onStickersChanged() { look.read() } }

    Column {
        id: all
        width: look.width
        spacing: Ui.sp(22)

        Item {
            id: book
            readonly property real fit: Math.min(1.15, width / page.width)
            width: parent.width
            height: page.height * fit + Ui.sp(52)

            Row {
                x: Math.round((parent.width - width) / 2)
                spacing: Ui.sp(14)
                IconButton {
                    iconName: "chevron-left"
                    tip: qsTr("Earlier month")
                    enabled: look.ago < look.months && !look.turning
                    onClicked: look.leaf(1)
                }
                IconButton {
                    iconName: "chevron-right"
                    tip: qsTr("Later month")
                    enabled: look.ago > 0 && !look.turning
                    onClicked: look.leaf(-1)
                }
                AppButton {
                    compact: true
                    secondary: true
                    iconName: "download"
                    text: qsTr("Save as picture")
                    onClicked: look.save()
                }
            }
            Item {
                id: holder
                x: Math.round((parent.width - width) / 2)
                y: Ui.sp(46)
                width: page.width * book.fit
                height: page.height * book.fit
                ScrapShade { anchors.fill: parent; fall: [2, 5, 10, 26] }
                Item {
                    width: page.width
                    height: page.height
                    scale: book.fit
                    transformOrigin: Item.TopLeft
                    ScrapSpread {
                        id: page
                        month: look.month
                        done: look.done
                        onLooked: show => {
                            const own = look.finished.find(one => one.link === show.link)
                            if (own) story.show = own
                            else App.openShowInfo(show.link, show.provider, show.title, show.cover)
                        }
                    }
                }
                Repeater {
                    model: [1, -1]
                    MouseArea {
                        id: corner
                        required property int modelData
                        readonly property bool there: modelData > 0 ? look.ago < look.months : look.ago > 0
                        visible: there && !look.turning
                        x: modelData > 0 ? 0 : holder.width - width
                        y: holder.height - height
                        width: Ui.sp(44)
                        height: width
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData > 0 ? qsTr("Earlier month") : qsTr("Later month")
                        Accessible.onPressAction: look.leaf(modelData)
                        onClicked: look.leaf(modelData)
                        ScrapCut {
                            x: corner.modelData > 0 ? 0 : parent.width - width
                            y: parent.height - height
                            width: corner.containsMouse ? parent.width : parent.width * 0.55
                            height: width
                            Behavior on width { NumberAnimation { duration: Theme.dur(140) } }
                            color: Theme.night ? "#6d6052" : "#fffaee"
                            cut: corner.modelData > 0 ? [0, 0, 1, 1, 0, 1] : [1, 0, 1, 1, 0, 1]
                            rest: [1, 3, 4, 8]
                        }
                    }
                }
                ShaderEffectSource {
                    id: old
                    width: 1
                    height: 1
                    visible: false
                    sourceItem: page
                    live: false
                    textureSize: Qt.size(holder.width * 1.5, holder.height * 1.5)
                    onScheduledUpdateCompleted: {
                        if (!look.turning || look.turned > 0) return
                        look.ago = look.wanted
                        look.read()
                        Sounds.play("page", 0.9, 0.8)
                        over.restart()
                    }
                }
                Loader {
                    anchors.fill: parent
                    active: look.turning
                    sourceComponent: ShaderEffect {
                        readonly property real t: look.turned
                        readonly property real way: look.way
                        property var from: old
                        property var to: ShaderEffectSource { sourceItem: page; textureSize: old.textureSize; hideSource: false }
                        fragmentShader: "qrc:/App/src/ui/shaders/scrapbook_leaf.frag.qsb"
                    }
                }
                NumberAnimation {
                    id: over
                    target: look
                    property: "turned"
                    from: 0.001
                    to: 1
                    duration: Theme.dur(620)
                    easing.type: Easing.InOutSine
                    onFinished: {
                        look.turning = false
                        look.turned = 0
                    }
                }
            }
        }

        Item {
            visible: look.finished.length > 0
            width: parent.width
            height: Ui.sp(176)
            Text {
                id: label
                x: Ui.sp(4)
                text: qsTr("Finished")
                color: Theme.textPrimary
                font.pixelSize: Ui.tp(24)
                Accessible.role: Accessible.Heading
            }
            ListView {
                anchors { left: parent.left; right: parent.right; top: label.bottom; bottom: parent.bottom; topMargin: Ui.sp(10) }
                orientation: ListView.Horizontal
                spacing: Ui.sp(18)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: look.finished
                delegate: Item {
                    id: one
                    required property int index
                    required property var modelData
                    width: Ui.sp(86)
                    height: Ui.sp(128)
                    Item {
                        x: Ui.sp(4)
                        y: Ui.sp(8)
                        width: Ui.sp(78)
                        height: Ui.sp(112)
                        rotation: hand.containsMouse ? 0 : [-2.5, 2, -1, 3][one.index % 4]
                        scale: hand.containsMouse ? 1.08 : 1
                        Behavior on rotation { NumberAnimation { duration: Theme.dur(130) } }
                        Behavior on scale { NumberAnimation { duration: Theme.dur(130) } }
                        ScrapCut { anchors.fill: parent; color: "#fffdf6"; rest: [1, 2, 3, 8] }
                        ScrapPoster { anchors { fill: parent; margins: Ui.sp(4); bottomMargin: Ui.sp(22) } decodeWidth: 180; source: one.modelData.cover ?? "" }
                        ScrapPic { x: (parent.width - width) / 2; y: parent.height - height + Ui.sp(3); width: Ui.sp(24); height: Ui.sp(23); rotation: 10; name: "star" + (one.index % 3 + 1); dim: "tack" }
                    }
                    MouseArea {
                        id: hand
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        Accessible.role: Accessible.Button
                        Accessible.name: one.modelData.title
                        Accessible.onPressAction: story.show = one.modelData
                        onClicked: story.show = one.modelData
                    }
                    Loader {
                        active: hand.containsMouse && !story.active
                        sourceComponent: AppToolTip { parent: one; text: one.modelData.title; visible: true }
                    }
                }
            }
        }

        Item {
            width: parent.width
            height: head.height + sheet.implicitHeight + Ui.sp(44)
            ScrapPaper { anchors.fill: parent; fall: [1, 2, 4, 10] }
            Text {
                id: head
                x: Ui.sp(24)
                y: Ui.sp(14)
                text: qsTr("Stickers")
                color: Theme.textPrimary
                font.pixelSize: Ui.tp(27)
            }
            ScrapStickerSheet {
                id: sheet
                anchors { left: parent.left; right: parent.right; top: head.bottom; leftMargin: Ui.sp(14); rightMargin: Ui.sp(14); topMargin: Ui.sp(8) }
            }
        }
    }

    Loader {
        id: story
        property var show: null
        active: show !== null
        sourceComponent: Popup {
            id: opened
            readonly property var of: story.show ?? ({ link: "", title: "", cover: "" })
            parent: Overlay.overlay
            x: 0
            y: 0
            width: parent.width
            height: parent.height
            modal: true
            focus: true
            padding: 0
            visible: true
            closePolicy: Popup.CloseOnEscape
            onClosed: story.show = null
            Overlay.modal: Item {}
            background: Rectangle { color: Theme.pal.scrim }
            enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.dur(160) } }
            contentItem: Item {
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: opened.close() }
                ScrapStory {
                    anchors.centerIn: parent
                    width: implicitWidth
                    height: implicitHeight
                    scale: Math.min(1, (parent.width - Ui.sp(40)) / implicitWidth, (parent.height - Ui.sp(80)) / implicitHeight)
                    show: opened.of
                    onClose: opened.close()
                    onOpen: {
                        opened.close()
                        App.openShowInfo(opened.of.link, opened.of.provider, opened.of.title, opened.of.cover)
                    }
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: banner
    // browse, details, library, history, statistics, settings, downloads or logs
    property string scene: ""
    property string sub: ""
    property real lower: 0
    property real free: 0
    property string title: ""
    property url picture
    property var scenes: []
    property string show: ""
    property bool staged: false
    function stage() { staged = scenes.length === 6 && (staged || picture.toString() === "") }
    // what a show brings comes one after another, so judged once all of it is here
    onScenesChanged: Qt.callLater(stage)
    onPictureChanged: Qt.callLater(stage)
    onShowChanged: { staged = false; Qt.callLater(stage) }
    property Flickable view: null
    property bool slim: false
    // the button the drawing leaves room for
    property Item tool: null
    readonly property real own: look.skin?.tall ?? 0
    property real tall: own || Ui.sp(Theme.look.pageTop.tall)
    default property alias content: words.data

    property real trail: 0
    property string barTitle: title

    readonly property real scrolled: view ? Math.max(0, view.contentY - view.originY) : 0
    readonly property real kept: look.skin?.foot ?? 0
    property real held: 0
    readonly property real away: Math.min(height - kept + trail, scrolled + held)
    readonly property real gone: Math.min(height - kept, away)
    readonly property real room: Math.max(kept, height + trail - held)
    // call before search words change the list, so tools stay put and hits begin below
    function hold(words) {
        const far = away
        held = words === "" ? 0 : far
        const settle = () => { (view as ItemView)?.forceLayout(); view.contentY = view.originY + far - banner.held }
        settle()
        Qt.callLater(settle)
    }
    readonly property bool stuck: gone >= height - Math.max(kept, Ui.barHeight) - 1
    readonly property real below: height + trail - away

    anchors { left: parent?.left; right: parent?.right }
    y: -gone
    z: 5
    height: tall

    Skinned { id: look; anchors.fill: parent; part: "Banner"; control: banner }
    Item {
        visible: banner.kept === 0 && banner.gone > banner.height - Ui.barHeight
        y: banner.gone
        width: parent.width
        height: Ui.barHeight
        clip: true
        Skinned { id: paper; width: parent.width; height: banner.height; part: "Paper"; control: paper }
    }
    Item {
        id: words
        anchors.fill: parent
        visible: opacity > 0
        enabled: !(banner.stuck && look.skin?.steady)
        opacity: look.skin?.steady ? 1 : 1 - Math.max(0, Math.min(1, (banner.gone - 8) / 60))
    }
    Loader { anchors.fill: parent; active: Theme.look.pageTop.lid; sourceComponent: Skinned { part: "Lid"; control: banner } }
    // the page before still shows as this one comes, and would put back what it found
    Binding { target: Ui; property: "scrolled"; value: banner.scrolled; when: banner.visible && banner.Window.window !== null; restoreMode: Binding.RestoreNone }
    Binding { target: Ui; property: "scrollRoom"; value: banner.view ? Math.max(0, banner.view.contentHeight - banner.view.height) : 0; when: banner.visible && banner.Window.window !== null; restoreMode: Binding.RestoreNone }
    Binding { target: Ui; property: "barTitle"; value: banner.stuck ? banner.barTitle : ""; when: banner.visible && banner.Window.window !== null; restoreMode: Binding.RestoreNone }
}

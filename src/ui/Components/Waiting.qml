pragma ComponentBehavior: Bound
import QtQuick
import App

Column {
    id: waiting

    property bool loading: false
    // why it did not come; what a site answered follows an empty line
    property string failure: ""
    // what it does, as "Asking Anikoto", and over that what for
    property string doing: qsTr("Loading")
    property string title: ""
    property string sub: ""
    property url cover
    // on the player's dark surface
    property bool film: false
    Place.over: film
    readonly property bool failed: failure !== "" && !loading
    // the most room its picture takes
    property real tall: Ui.sp(200)
    // seconds since it began
    property int waited: 0
    property bool retries: true
    signal retried()
    default property alias ways: buttons.data
    readonly property color inkColor: film ? Theme.onOverlay : Theme.textPrimary
    readonly property color quiet: film ? Theme.onOverlayDim : Theme.textMuted

    spacing: Ui.sp(6)
    onLoadingChanged: if (loading) waited = 0
    Timer { interval: 1000; repeat: true; running: waiting.loading && waiting.visible; onTriggered: waiting.waited += 1 }

    component Line: Text {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, waiting.width)
        visible: text !== ""
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
    }

    Skinned {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(waiting.width, Ui.sp(640))
        height: waiting.tall
        part: "Loading"
        control: waiting
    }
    Item { width: 1; height: Ui.sp(8) }
    Line { text: waiting.title; color: waiting.inkColor; font.pixelSize: Ui.tp(Theme.headingSize) }
    Line { text: waiting.sub; color: waiting.inkColor; font.pixelSize: Ui.tp(Theme.bodySize) }
    Line {
        visible: !waiting.failed
        text: waiting.waited < 4 ? waiting.doing : waiting.doing + " · " + qsTr("%1 s").arg(waiting.waited)
        color: waiting.quiet
        font.pixelSize: Ui.tp(Theme.bodySize)
    }
    Line {
        width: Math.min(waiting.width, Ui.sp(640))
        visible: waiting.failed
        text: waiting.failure.split("\n\n")[0]
        wrapMode: Text.Wrap
        maximumLineCount: 5
        color: waiting.film ? waiting.inkColor : Theme.danger
        font.pixelSize: Ui.tp(Theme.bodySize)
    }
    Line {
        width: Math.min(waiting.width, Ui.sp(640))
        visible: waiting.failed && text !== ""
        text: waiting.failure.split("\n\n").slice(1).join("\n").trim()
        wrapMode: Text.Wrap
        maximumLineCount: 4
        color: waiting.quiet
        font.pixelSize: Ui.tp(Theme.captionSize)
    }
    Item { width: 1; height: Ui.sp(6); visible: buttons.visible }
    Row {
        id: buttons
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Ui.sp(10)
        visible: waiting.failed || waiting.film
        AppButton {
            visible: waiting.failed && waiting.retries
            iconName: "refresh-cw"
            text: qsTr("Try again")
            onClicked: waiting.retried()
        }
    }
}

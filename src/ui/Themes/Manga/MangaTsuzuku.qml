import QtQuick
import QtQuick.Controls
import App

AbstractButton {
    id: tsuzuku
    objectName: "mangaTsuzuku"
    property url picture
    // whose it is
    property string link: ""
    property bool there: false
    // ms time of arm(), a frame kept within 5 s of it counts as leaving
    property real armed: 0
    function arm() { armed = Date.now() }
    function keep(show) {
        if (Date.now() - armed > 5000 || !App.settings.visitors) return
        const kept = App.keepsakes.lastFrame(show)
        if (kept === "") return
        armed = 0
        picture = kept
        link = show
        there = true
    }
    visible: there
    implicitHeight: Ui.sp(32)
    implicitWidth: shot.width + word.implicitWidth + Ui.sp(20)
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: qsTr("To be continued")
    Keys.onPressed: event => Ui.clickOnEnter(event, tsuzuku)
    onClicked: {
        there = false
        App.resumeFromHistory(link)
    }
    readonly property bool seen: there && visible
    onSeenChanged: if (seen) {
        Secrets.find("m-tsuzuku")
        Sounds.play("knock", 0.9)
    }
    background: Rectangle {
        color: tsuzuku.hovered ? "#c4000f" : "#1b1718"
        rotation: -2
        antialiasing: true
    }
    contentItem: Row {
        leftPadding: Ui.sp(4)
        spacing: Ui.sp(8)
        Picture {
            id: shot
            anchors.verticalCenter: parent.verticalCenter
            width: height * 16 / 9
            height: tsuzuku.height - Ui.sp(8)
            source: tsuzuku.picture
            fillMode: Image.PreserveAspectFit
            sourceSize.width: 160
            asynchronous: true
        }
        Text { id: word; anchors.verticalCenter: parent.verticalCenter; text: "つづく"; color: "#ffffff"; font.pixelSize: Ui.tp(18) }
    }
    Place.pointer: Qt.PointingHandCursor
    FocusRing { shown: tsuzuku.visualFocus }
    Tip { visible: tsuzuku.hovered; text: qsTr("To be continued") }

    Connections {
        target: App.keepsakes
        // the player also keeps a frame on pause, which is no leaving
        function onFrameKept(link) {
            if (Ui.page !== MainWindow.Player && (!Ui.mpv || Ui.mpv.state !== MpvPlayer.Playing)) tsuzuku.keep(link)
        }
    }
    property int was: 0
    Component.onCompleted: was = Ui.page
    Connections {
        target: Ui
        function onPageChanged() {
            const left = tsuzuku.was === MainWindow.Player && Ui.page !== MainWindow.Player
            tsuzuku.was = Ui.page
            if (Ui.page === MainWindow.Player) tsuzuku.there = false
            if (!left || !Ui.mpv || Ui.mpv.state !== MpvPlayer.Paused) return
            tsuzuku.arm()
            App.playlist.keepFrame()
        }
    }
    Connections {
        target: Ui.mpv ?? null
        function onMpvStateChanged() { if (Ui.mpv.state === MpvPlayer.Stopped) tsuzuku.arm() }
    }
    Connections {
        target: Ui.root ?? null
        function onMiniDismissedChanged() { if (Ui.root.miniDismissed) tsuzuku.arm() }
    }
}

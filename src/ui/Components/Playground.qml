import QtQuick
import App

Item {
    id: ground
    readonly property string page: ({ [MainWindow.Browse]: "browse", [MainWindow.Details]: "details", [MainWindow.Library]: "library",
                                      [MainWindow.Player]: "player", [MainWindow.Downloads]: "downloads", [MainWindow.History]: "history",
                                      [MainWindow.Settings]: "settings", [MainWindow.Logs]: "logs" })[Ui.page] ?? ""
    // below the pages, so what a theme puts there lies behind every poster, word and button
    property Item under: null
    // a loader, an error or a game lies over the page
    property bool covered: false
    readonly property bool lively: visible && !covered && page !== "player" && App.settings.visitors && Theme.alive && !Theme.reduceMotion
    // a press on an empty spot, for a theme whose part takes them (Skin.takes)
    readonly property bool held: hand.pressed
    signal pressed(real x, real y)
    signal moved(real x, real y)
    signal released(real x, real y)
    // heard from the window, since a hover handler up here would keep the pointer from every cover below
    readonly property bool pointed: eye.hovered
    readonly property point pointer: Qt.point(eye.point.position.x - x, eye.point.position.y - y)
    HoverHandler { id: eye; parent: ground.parent; enabled: look.skin?.watches ?? false }

    MouseArea {
        id: hand
        anchors.fill: parent
        enabled: (look.skin?.takes ?? false) && !ground.covered && ground.page !== "player"
        preventStealing: true
        // or its arrow, there from the start and even while disabled, hides every pointer below
        cursorShape: undefined
        onPressed: mouse => {
            mouse.accepted = App.emptyAt(ground, mouse.x, mouse.y)
            if (!mouse.accepted) return
            Ui.root.focusCurrentPage()
            ground.pressed(mouse.x, mouse.y)
        }
        onPositionChanged: mouse => ground.moved(mouse.x, mouse.y)
        onReleased: mouse => ground.released(mouse.x, mouse.y)
        onCanceled: ground.released(mouseX, mouseY)
    }
    Skinned { id: look; anchors.fill: parent; part: "Play"; control: ground }
}

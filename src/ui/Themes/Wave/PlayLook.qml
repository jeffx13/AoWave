pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property Playground control
    takes: true
    watches: bath.count > 0

    Item {
        parent: look.control.under
        anchors.fill: parent
        visible: look.visible
        Bubbles {
            id: bath
            anchors.fill: parent
            hand: look.control.pointer
            near: look.control.pointed
            onOpened: what => {
                if (what === "fish") { Sounds.play("splash", 1.2, 0.5); look.wave?.fished() }
                else look.wave?.keepPearl()
            }
        }
    }
    Connections {
        target: look.control
        function onPressed(x, y) { bath.press(x, y) }
        function onMoved(x, y) { bath.carry(x, y) }
        function onReleased(x, y) { bath.release() }
    }
    Connections {
        target: Ui
        function onPageChanged() { bath.clear() }
    }
    // null while another theme takes over
    readonly property WaveTheme wave: Theme.look as WaveTheme
    Connections {
        target: Theme.look
        ignoreUnknownSignals: true
        // the painting and the side bar heave by themselves
        function onShaken() {
            if (look.control.covered || look.control.page === "player") return
            Sounds.play("splash", 0.8, 0.7)
            Sounds.play("surf", 1, 0.8)
            Secrets.find("w-slosh")
        }
    }
    // the theme is made before the window, so its moves reach the water from here
    Connections {
        target: Ui.root
        enabled: Theme.alive && !Theme.reduceMotion
        function onXChanged() { look.wave?.move(Ui.root.x, Ui.root.y) }
        function onYChanged() { look.wave?.move(Ui.root.x, Ui.root.y) }
    }
}

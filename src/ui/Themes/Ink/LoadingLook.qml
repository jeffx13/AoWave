pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property Waiting control
    readonly property bool moves: control.visible && control.loading && !Theme.reduceMotion
    // where it stands when it does not run: whole and in the middle
    property real run: 0.42
    onMovesChanged: if (!moves) run = 0.42
    NumberAnimation on run { running: look.moves; from: 0; to: 1; duration: 4400; loops: Animation.Infinite } // uilint: ok a wait
    readonly property real wide: Math.min(width * 0.6, height * 1.9)
    readonly property real at: -wide * 0.3 + run * (width - wide * 0.4)
    readonly property real ground: height - Ui.sp(16)
    opacity: Math.min(1, run * 8, (1 - run) * 8)
    Tinted {
        y: look.ground - Ui.sp(12)
        width: parent.width
        height: Ui.sp(24)
        source: "qrc:/App/resources/themes/ink/dry-1.webp"
        ink: look.pal.text
        opacity: 0.45
    }
    Repeater {
        model: 9
        Tinted {
            required property int index
            readonly property real age: ((look.run * 14 + index * 0.618) % 1)
            x: look.at + look.wide * (0.27 - age * 0.27 - (index % 3) * 0.05)
            y: look.ground - height * 0.6 - Math.sin(age * 2.6) * Ui.sp(6 + index % 4 * 6)
            width: Ui.sp(18 + index % 3 * 10) * (0.5 + age)
            height: width * 0.66
            source: "qrc:/App/resources/themes/ink/splash-" + (1 + index % 2) + ".webp"
            ink: look.pal.text
            opacity: 0.6 * (1 - age * age)
            rotation: -12 - index * 3
        }
    }
    InkHorse {
        width: look.wide
        x: look.at
        y: look.ground - height * 0.93
        t: look.run * 11
        ink: look.pal.text
    }
}

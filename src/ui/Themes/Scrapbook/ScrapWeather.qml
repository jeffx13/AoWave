pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: sky
    readonly property string kind: World.weather === "rain" || World.weather === "storm" ? "rain" : World.weather === "snow" ? "snow" : ""
    readonly property bool falls: kind !== "" && visible && Theme.alive && !Theme.reduceMotion
    readonly property int many: Math.ceil(width / Ui.sp(kind === "rain" ? 36 : 58) * (0.6 + 0.8 * World.fall))
    clip: true
    SlowClock { id: clock; on: sky.falls }

    Loader {
        anchors.fill: parent
        active: sky.kind === "rain" && !Theme.reduceMotion
        sourceComponent: Item {
            Repeater {
                model: sky.many
                Rectangle {
                    required property int index
                    readonly property real long_: Ui.sp(13 + index * 7 % 11)
                    readonly property real way: sky.height + long_
                    readonly property real along: (index * 0.618 % 1 + clock.time * Ui.sp(150 + index * 13 % 50) / way) % 1
                    x: (index + index * 0.377 % 1) * sky.width / sky.many - along * Ui.sp(40) * World.wind
                    y: along * way - long_
                    width: 1.4
                    height: long_
                    rotation: 30 * World.wind + 4
                    antialiasing: true
                    color: Theme.night ? "#70d3c6b0" : "#66574a38"
                }
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: sky.kind === "snow" && !Theme.reduceMotion
        sourceComponent: Item {
            Repeater {
                model: sky.many
                Tinted {
                    required property int index
                    readonly property real side: Ui.sp(11 + index * 5 % 10)
                    readonly property real way: sky.height + side
                    readonly property real along: (index * 0.618 % 1 + clock.time * Ui.sp(22 + index * 7 % 14) / way) % 1
                    x: (index + index * 0.377 % 1) * sky.width / sky.many + Math.sin(clock.time * 0.9 + index) * Ui.sp(9) - along * Ui.sp(70) * World.wind
                    y: along * way - side
                    width: side
                    height: side
                    rotation: clock.time * (index % 2 ? 20 : -16)
                    source: "qrc:/App/resources/themes/scrapbook/snow-" + index % 8 + ".webp"
                    ink: Theme.night ? "#dce8fa" : "#4f6890"
                    opacity: 0.75
                }
            }
        }
    }
}

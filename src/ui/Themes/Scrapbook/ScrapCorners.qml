pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: held
    property real size: Ui.sp(24)
    property real out: 0
    property bool dark: Theme.night
    Repeater {
        model: 4
        ScrapPic {
            required property int index
            readonly property bool atRight: index === 0 || index === 3
            readonly property bool atFoot: index < 2
            width: held.size
            height: held.size
            x: atRight ? held.width - width + held.out : -held.out
            y: atFoot ? held.height - height + held.out : -held.out
            // the picture is drawn for the lower right corner
            rotation: index * 90
            name: "corner"
            dim: "corner"
            dark: held.dark
        }
    }
}

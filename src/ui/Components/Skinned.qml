import QtQuick
import App

// draws a control the theme's way, by Themes/<its folder>/<part>Look.qml, which is handed the control
Loader {
    required property string part
    required property Item control
    readonly property Skin skin: item as Skin
    readonly property string at: Theme.part(part)
    // true for what is only drawn into a picture, as it never shows itself
    property bool inSight: visible
    property bool placed: false
    // the theme changed while off or out of sight, so the new part loads once wanted
    property bool stale: false
    function draw() {
        stale = false
        // read anew, as what switches a part on may hear of a theme change before at does
        setSource(Theme.part(part), { control: control, lies: control.Place.self })
    }
    onAtChanged: {
        if (!placed || source.toString() === at) return
        if (active && inSight) return draw()
        stale = true
        source = ""
    }
    onActiveChanged: if (active && stale) draw()
    onInSightChanged: if (active && inSight && stale) draw()
    Component.onCompleted: {
        placed = true
        if (active) draw()
        else stale = true
    }
}

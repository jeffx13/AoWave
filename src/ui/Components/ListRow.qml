import QtQuick

Item {
    id: row

    property bool current: false
    property bool selected: false
    property bool hovered: false
    property bool keyed: false
    property bool lined: true
    property bool last: false
    // for a theme's ticket, an episode's number or icon name, day and whether it is seen
    property string stub: ""
    property int sheet: 0
    property bool seen: false
    property bool whole: false
    // its episode is asked for
    signal taken()
    readonly property Skin skin: look.skin
    readonly property bool overlay: Ui.inOverlay(row)
    readonly property color ink: look.skin?.ink ?? Theme.textPrimary

    Skinned { id: look; anchors.fill: parent; z: -1; part: "ListRow"; control: row }
    property FocusRing ring: null
    onKeyedChanged: ring = Ui.lend(Ui.ring, row, keyed, ring, { outset: 0 })
}

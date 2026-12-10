pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: choice
    // as a Segmented takes them
    property var parts: []
    property string current: ""
    property alias previewFont: box.previewFont
    signal picked(string key)

    readonly property int at: parts.findIndex(part => part.key === current)
    readonly property SettingRow row: {
        for (let at = parent; at; at = at.parent)
            if (at instanceof SettingRow) return at as SettingRow
        return null
    }
    readonly property PanelCard card: {
        for (let at = row?.parent ?? null; at; at = at.parent)
            if (at instanceof PanelCard) return at as PanelCard
        return null
    }
    readonly property real room: row ? row.width : Ui.sp(460)
    readonly property real beside: row ? row.width - row.named - row.gap : room
    readonly property bool few: parts.length > 1 && parts.length < 6
    // no icons or counts in these parts, or their width would loop on itself
    readonly property real whole: bar.whole(false, false) + bar.inset * 2
    readonly property real least: whole - parts.length * bar.pad * 0.35
    readonly property bool strip: few && least <= room
    function fit(whole, least) { return whole <= beside ? whole : least <= beside ? beside : room }
    readonly property bool lone: parts.length === 0 || (parts.length === 1 && at === 0)
    function pick(index) { if (index !== at) picked(parts[index].key) }

    readonly property real natural: lone ? 0 : strip ? fit(whole, least) : fit(box.implicitWidth, box.implicitWidth)
    readonly property bool evened: card !== null && card.even > natural && card.even <= beside && card.even - natural < Ui.sp(18)
    // measured apart, since the word's own width follows this one
    readonly property real said: { void lettering.font; return Math.ceil(lettering.advanceWidth(word.text)) + 1 }
    width: lone ? Math.min(said, room) : evened ? card.even : natural
    height: Ui.sp(34)
    FontMetrics { id: lettering; font: word.font }

    Text {
        id: word
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        visible: choice.lone
        text: choice.parts.length > 0 ? choice.parts[0].label : "–"
        elide: Text.ElideRight
        color: Theme.onOverlayMuted
        font.pixelSize: Ui.tp(Theme.bodySize)
    }

    Segmented {
        id: bar
        width: choice.width
        visible: choice.strip
        parts: choice.few ? choice.parts : []
        current: choice.current
        onPicked: key => choice.pick(choice.parts.findIndex(part => part.key === key))
    }
    AppComboBox {
        id: box
        visible: !choice.strip && !choice.lone
        width: choice.width
        height: choice.height
        model: choice.parts.map(part => part.label)
        currentIndex: choice.at
        // a longer list sends it to its first entry
        onModelChanged: currentIndex = Qt.binding(() => choice.at)
        onActivated: index => {
            choice.pick(index)
            // rebound, so a pick that could not be had is not shown as picked
            currentIndex = Qt.binding(() => choice.at)
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick

Text {
    id: link
    signal clicked()
    readonly property bool hovered: hover.hovered

    readonly property Shades pal: Ui.shadesOf(link)
    color: hovered ? pal.text : pal.link
    font.pixelSize: Ui.tp(Theme.captionSize)
    font.underline: hovered
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: link.clicked()
    Keys.onPressed: event => {
        if (event.isAutoRepeat) return
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            event.accepted = true
            link.clicked()
        }
    }
    // a hit area wider than the text, so a near miss still lands
    Item {
        anchors { fill: parent; margins: -Ui.sp(6) }
        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: link.clicked() }
    }
    // the theme's own line under it, where no icon before it says that it is a link
    Loader {
        active: Theme.look.underline !== "" && link.leftPadding === 0
        x: link.horizontalAlignment === Text.AlignRight ? link.width - width : 0
        y: link.baselineOffset + Ui.sp(3)
        width: link.contentWidth
        height: link.inked ? 1 : 2
        sourceComponent: Rectangle { color: link.inked ? link.color : Theme.look.underline }
    }
    readonly property bool inked: Theme.look.underline === "text"
    Binding on color { when: link.inked; value: link.hovered ? link.pal.link : link.pal.text }
    FocusRing { shown: link.activeFocus; radius: 4 }
}

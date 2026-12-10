pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

TextEdit {
    id: richText
    // off where the caller routes links itself, since its own handler runs beside this one
    property bool opensLinks: true
    // for a name, whose menu searches all of it when nothing is selected
    property bool searchesWhole: false
    // a click on its words does something
    property bool acts: false
    signal acted()
    ContextMenu.onRequested: (position) => { textMenu.active = true; (textMenu.item as TextMenu).popup(position) }
    Loader { id: textMenu; active: false; sourceComponent: TextMenu { target: richText } }
    readOnly: true
    selectByMouse: true
    textFormat: TextEdit.RichText
    wrapMode: TextEdit.Wrap
    color: Theme.textSecondary
    selectionColor: Theme.selection
    selectedTextColor: color
    font.pixelSize: Ui.tp(Theme.bodySize)

    // text from sites, so only web links leave the app, never files or other schemes
    onLinkActivated: (link) => { if (opensLinks && /^https?:\/\//i.test(link)) Qt.openUrlExternally(link) }
    HoverHandler {
        id: over
        readonly property bool onWords: {
            const at = point.position, last = richText.positionToRectangle(richText.positionAt(at.x, at.y))
            return at.y >= last.y && at.y <= last.y + last.height && Math.abs(at.x - last.x) <= last.height * 0.4
        }
        cursorShape: richText.hoveredLink !== "" || richText.acts && onWords ? Qt.PointingHandCursor : onWords ? Qt.IBeamCursor : Qt.ArrowCursor
    }
    TapHandler {
        enabled: richText.acts
        onTapped: if (over.onWords && richText.selectedText === "") richText.acted()
    }
    font.underline: acts && over.hovered && over.onWords
}

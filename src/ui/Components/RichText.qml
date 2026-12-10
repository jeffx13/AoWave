pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

TextEdit {
    id: richText
    // off where the caller routes links itself, since its own handler runs beside this one
    property bool opensLinks: true
    // a name: with nothing selected, its menu searches all of it
    property bool searchesWhole: false
    ContextMenu.onRequested: (position) => { textMenu.active = true; (textMenu.item as TextMenu).popup(position) }
    Loader { id: textMenu; active: false; sourceComponent: TextMenu { target: richText } }
    readOnly: true
    selectByMouse: true
    textFormat: TextEdit.RichText
    wrapMode: TextEdit.Wrap
    color: Theme.textSecondary
    selectionColor: Theme.selection
    selectedTextColor: color
    font.pixelSize: Ui.sp(Theme.bodySize)

    // site text: only a web link leaves the app, never a file or another app's scheme
    onLinkActivated: (link) => { if (opensLinks && /^https?:\/\//i.test(link)) Qt.openUrlExternally(link) }
    HoverHandler {
        enabled: parent.hoveredLink.length > 0
        cursorShape: Qt.PointingHandCursor
    }
}

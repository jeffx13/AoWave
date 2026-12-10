import QtQuick
import QtQuick.Controls

// in an Item of its own, since a layout would place its scroll bar
ListView {
    id: view
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ScrollBar.vertical: AppScrollBar {
        parent: view.parent
        anchors { top: view.top; bottom: view.bottom; left: view.right; leftMargin: Ui.sp(4) }
    }
}

import QtQuick
import App

Skin {
    id: look
    required property var control
    // where the page's own torn strip is not the edge already
    readonly property bool shows: Ui.scrolled > 6 && control.starts > Ui.sp(60)
    ScrapLid { visible: look.shows; y: -Ui.sp(45); width: look.width; height: Ui.sp(56) }
}

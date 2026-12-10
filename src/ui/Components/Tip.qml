import QtQuick
import App

// an AppToolTip built only while it shows, as most never do
Belonging {
    id: tip
    property bool visible: false
    property string text: ""
    property AppToolTip shownTip: null
    onVisibleChanged: shownTip = Ui.lend(Ui.tip, parent, visible, shownTip, { parent: parent, by: tip })
}

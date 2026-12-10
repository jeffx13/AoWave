pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

Item {
    id: sideBar

    property bool chromeVisible: true
    signal pageRequested(int page)

    readonly property int rail: Ui.sp(62)
    // the pin, seven pages and the light, nine in all, share a short window
    readonly property int itemHeight: Math.min(Ui.sp(52), (height - Ui.sp(20)) / 9)
    readonly property int tile: Math.min(Ui.sp(44), itemHeight - Ui.sp(4))
    readonly property real labelWidth: {
        let widest = 0
        for (const column of [topItems, bottomItems])
            for (let i = 0; i < column.children.length; ++i)
                widest = Math.max(widest, (column.children[i] as SideItem)?.labelWidth ?? 0)
        return widest
    }
    readonly property int expandedWidth: Math.max(Ui.sp(170), rail + Math.ceil(labelWidth) + Ui.sp(29))
    property bool locked: String(App.settings.value("ui/sidebarLocked", false)) === "true"
    property bool lockedExpanded: String(App.settings.value("ui/sidebarExpanded", false)) === "true"
    onLockedChanged: App.settings.setValue("ui/sidebarLocked", locked)
    onLockedExpandedChanged: App.settings.setValue("ui/sidebarExpanded", lockedExpanded)
    property bool hoverExpanded: false
    // Tab through the items opens it, so each name shows with its focus ring
    property int focusedItems: 0
    readonly property bool expanded: locked ? lockedExpanded : hoverExpanded || focusedItems > 0
    readonly property real docked: locked ? width : Math.min(width, rail)
    readonly property real glow: look.skin?.glow ?? 1

    function requestExpand() { if (!locked) expandTimer.restart() }

    visible: width > 0
    focus: false
    // a theme's marks may reach out over the page (Skin.inset)
    clip: !(look.skin?.inset > 0)
    width: chromeVisible ? (expanded ? expandedWidth : rail) : 0
    Behavior on width { NumberAnimation { duration: Theme.dur(170); easing.type: Easing.OutCubic } }

    Skinned { id: look; anchors.fill: parent; part: "Side"; control: sideBar }

    HoverHandler { onHoveredChanged: if (!hovered) { expandTimer.stop(); sideBar.hoverExpanded = false } }
    Timer { id: expandTimer; interval: 200; onTriggered: if (!sideBar.locked) sideBar.hoverExpanded = true }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton; onWheel: {} }

    component SideItem: Item {
        id: si
        property int page: -1
        property string icon: ""
        property string label: ""
        property string action: ""
        property bool needsShow: false
        property int badge: 0
        property bool alert: false
        readonly property real labelWidth: labelText.implicitWidth
        // how far the bar is open beside the signs
        readonly property real opened: Math.max(0, width - sideBar.rail)
        // what it does where it is no page
        signal pressed()
        readonly property bool hovered: itemHover.hovered && isEnabled
        width: parent ? parent.width : 0
        height: sideBar.itemHeight
        // Logs opens from Settings
        property bool isSelected: (Ui.page === MainWindow.Logs ? MainWindow.Settings : Ui.page) === page
        readonly property bool isEnabled: needsShow ? App.show.exists : true
        readonly property real glow: sideBar.glow
        opacity: isEnabled ? 1.0 : 0.35
        Behavior on opacity { NumberAnimation { duration: Theme.dur(140) } }

        function activate() { if (page < 0) pressed(); else if (isEnabled) sideBar.pageRequested(page) }
        activeFocusOnTab: isEnabled
        onActiveFocusChanged: sideBar.focusedItems += activeFocus ? 1 : -1
        Keys.onSpacePressed: activate()
        Keys.onReturnPressed: activate()
        Keys.onEnterPressed: activate()
        Accessible.role: page < 0 ? Accessible.Button : Accessible.PageTab
        Accessible.name: alert ? qsTr("%1, new errors").arg(label) : label
        Accessible.selected: isSelected
        Accessible.focusable: true
        Accessible.onPressAction: activate()

        Item {
            id: sideIcon
            x: (sideBar.rail - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            width: sideBar.tile
            height: width
            Skinned { id: mark; anchors.fill: parent; part: "SideMark"; control: si }
            AppIcon {
                anchors.centerIn: parent
                name: si.icon
                filled: si.page >= 0 && si.isSelected
                size: Ui.sp(23)
                color: mark.skin?.ink ?? Theme.pal.deepInk
            }
            FocusRing { shown: si.activeFocus; outset: 0 }
        }
        CountBadge {
            anchors { right: sideIcon.right; top: sideIcon.top }
            count: si.badge
            news: si.page === MainWindow.Library
            cap: 99
            opacity: si.glow
        }
        Rectangle {
            anchors { right: sideIcon.right; top: sideIcon.top; margins: Ui.sp(5) }
            visible: si.alert && si.badge === 0
            opacity: si.glow
            width: Ui.sp(9)
            height: width
            radius: width / 2
            color: Theme.pal.primary
            border { width: 1; color: Theme.pal.deepInk }
        }
        Text {
            id: labelText
            anchors { left: parent.left; leftMargin: sideBar.rail + Ui.sp(9); right: parent.right; rightMargin: Ui.sp(12); verticalCenter: parent.verticalCenter }
            text: si.label
            // the mark may reach under it
            color: mark.skin?.wordInk ?? Theme.pal.deepInk
            opacity: sideBar.expanded ? (si.isSelected || si.hovered ? 1 : 0.8) : 0
            font.pixelSize: Ui.tp(Theme.bodySize)
            elide: Text.ElideRight
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.dur(120) } }
        }
        HoverHandler { id: itemHover; onHoveredChanged: if (hovered) sideBar.requestExpand() }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: si.page < 0 ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
            cursorShape: si.isEnabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
            onClicked: mouse => {
                if (mouse.button !== Qt.RightButton) return si.activate()
                const menu = lightMenu.made()
                // its height is known once its rows are laid out
                menu.contentItem.forceLayout()
                menu.toggleFrom(si, sideBar.width, si.height - menu.implicitHeight)
            }
        }
        AppToolTip {
            x: sideBar.width + Ui.sp(6)
            y: Math.round((si.height - height) / 2)
            text: si.isEnabled ? Ui.tipWithKey(si.label, si.action) : qsTr("Open a show to see its details")
            visible: itemHover.hovered && (!sideBar.expanded || !si.isEnabled || Ui.keyFor(si.action) !== "")
        }
    }

    Column {
        id: topItems
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: Ui.sp(6) }

        Item {
            // the bar's own buttons and what lies on it take the night's colours
            Place.over: true
            opacity: sideBar.glow
            width: parent.width
            height: sideBar.itemHeight
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                x: (sideBar.rail - width) / 2
                iconName: "pin"
                active: sideBar.locked
                filled: sideBar.locked
                tip: sideBar.locked ? qsTr("Unlock sidebar") : (sideBar.expanded ? qsTr("Lock sidebar open") : qsTr("Lock sidebar collapsed"))
                onClicked: {
                    if (sideBar.locked) {
                        sideBar.locked = false
                    } else {
                        sideBar.lockedExpanded = sideBar.expanded
                        sideBar.locked = true
                    }
                }
            }
        }

        SideItem { page: MainWindow.Browse;   icon: "compass";  label: qsTr("Browse");   action: "pageSearch" }
        SideItem { page: MainWindow.Details;   icon: "details";  label: qsTr("Details");   action: "pageInfo"; needsShow: true }
        SideItem { page: MainWindow.Library;   icon: "library";  label: qsTr("Library");   action: "pageLibrary"; badge: Ui.newEpisodeShows }
        SideItem { page: MainWindow.Player;    icon: "video";    label: qsTr("Player");    action: "pagePlayer" }
        SideItem { page: MainWindow.Downloads; icon: "download"; label: qsTr("Downloads"); action: "pageDownloads"; badge: App.downloads.downloading
                   alert: App.downloads.failedForGood > 0 && Ui.page !== MainWindow.Downloads }
    }

    Column {
        id: bottomItems
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: Ui.sp(8) }
        SideItem { page: MainWindow.History;  icon: "history";     label: qsTr("History");  action: "pageHistory" }
        SideItem { page: MainWindow.Settings; icon: "settings";    label: qsTr("Settings"); action: "pageSettings" }
        SideItem {
            icon: Theme.night ? "moon" : "sun"
            label: Theme.night ? qsTr("Night") : qsTr("Day")
            isSelected: true
            onPressed: App.settings.daylight = Theme.night ? "day" : "night"
        }
    }

    Later {
        id: lightMenu
        anchors.fill: parent
        AppMenu {
            id: themes
            ActionGroup { id: lights }
            ActionGroup { id: looks }
            Instantiator {
                model: [["day", qsTr("Day")], ["night", qsTr("Night")], ["clock", qsTr("By the clock")]]
                delegate: Action {
                    required property var modelData
                    text: modelData[1]
                    checkable: true
                    checked: App.settings.daylight === modelData[0]
                    ActionGroup.group: lights
                    onTriggered: App.settings.daylight = modelData[0]
                }
                onObjectAdded: (index, object) => themes.insertAction(index, object as Action)
                onObjectRemoved: (index, object) => themes.removeAction(object as Action)
            }
            TextMenu.Separator {}
            Instantiator {
                model: [...Theme.all].concat([{ name: "surprise", label: qsTr("Surprise me") }])
                delegate: Action {
                    required property var modelData
                    text: modelData.label
                    checkable: true
                    checked: App.settings.themeName === modelData.name
                    ActionGroup.group: looks
                    onTriggered: App.settings.themeName = modelData.name
                }
                onObjectAdded: (index, object) => themes.insertAction(4 + index, object as Action)
                onObjectRemoved: (index, object) => themes.removeAction(object as Action)
            }
        }
    }
}

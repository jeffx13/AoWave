pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import App

Rectangle {
    id: sideBar

    property bool chromeVisible: true
    signal pageRequested(int page)

    // n / 1.15 keeps the size at UI scale 1
    readonly property int rail: Ui.sp(56 / 1.15)
    readonly property real labelWidth: {
        let widest = 0
        for (const column of [topItems, bottomItems])
            for (let i = 0; i < column.children.length; ++i)
                widest = Math.max(widest, (column.children[i] as SideItem)?.labelWidth ?? 0)
        return widest
    }
    readonly property int expandedWidth: Math.max(Ui.sp(168 / 1.15), rail + Math.ceil(labelWidth) + 12)
    // the pin and its open or collapsed state outlive a restart
    property bool locked: String(App.settings.value("ui/sidebarLocked", false)) === "true"
    property bool lockedExpanded: String(App.settings.value("ui/sidebarExpanded", false)) === "true"
    onLockedChanged: App.settings.setValue("ui/sidebarLocked", locked)
    onLockedExpandedChanged: App.settings.setValue("ui/sidebarExpanded", lockedExpanded)
    property bool hoverExpanded: false
    // Tab through the items opens it, so each name shows with its focus ring
    property int focusedItems: 0
    readonly property bool expanded: locked ? lockedExpanded : hoverExpanded || focusedItems > 0
    readonly property real docked: locked ? width : Math.min(width, rail)

    function requestExpand() { if (!locked) expandTimer.restart() }

    visible: width > 0
    focus: false
    clip: true
    width: chromeVisible ? (expanded ? expandedWidth : rail) : 0
    Behavior on width { NumberAnimation { duration: Theme.dur(170); easing.type: Easing.OutCubic } }

    gradient: Gradient {
        GradientStop { position: 0.0; color: Theme.surface }
        GradientStop { position: 1.0; color: Theme.surfaceDeep }
    }

    Rectangle {
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: 1
        color: Theme.border
    }

    HoverHandler { onHoveredChanged: if (!hovered) { expandTimer.stop(); sideBar.hoverExpanded = false } }
    Timer { id: expandTimer; interval: 200; onTriggered: if (!sideBar.locked) sideBar.hoverExpanded = true }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton; onWheel: {} }

    component SideBarIcon: Item {
        id: root

        property string glyph: ""
        property bool   active: false
        property bool   hovered: false
        property int    size: 36

        implicitWidth: size
        implicitHeight: size

        scale: active ? 1.0 : hovered ? 1.06 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }

        Rectangle {
            id: tile
            anchors.fill: parent
            radius: root.size * 0.3
            color: root.hovered && !root.active ? Theme.hoverFill : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.dur(140) } }

            Rectangle {
                id: fill
                anchors.fill: parent
                radius: parent.radius
                opacity: root.active ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Theme.dur(200); easing.type: Easing.OutCubic } }
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Theme.accentLight }
                    GradientStop { position: 1.0; color: Theme.accent2 }
                }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                    height: parent.height * 0.45
                    radius: parent.radius - 1
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.alpha(Theme.inkLight, 0.22) }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }
            }
        }

        MultiEffect {
            anchors.fill: tile
            source: fill
            z: -1
            shadowEnabled: true
            shadowBlur: 14 / blurMax
            shadowVerticalOffset: 2
            shadowColor: Qt.alpha(Theme.accent, 0.55)
            opacity: root.active ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(200) } }
        }

        AppIcon {
            anchors.centerIn: parent
            name: root.glyph
            size: Math.round(root.size * 0.5)
            color: root.active ? Theme.inkOn(Theme.accent)
                 : root.hovered ? Theme.textPrimary : Theme.textMuted
            Behavior on color { ColorAnimation { duration: Theme.dur(160) } }
        }
    }

    component SideItem: Item {
        id: si
        property int page: 0
        property string icon: ""
        property string label: ""
        property string action: ""
        property bool needsShow: false
        property int badge: 0
        property bool alert: false
        readonly property real labelWidth: labelText.implicitWidth
        width: parent ? parent.width : 0
        height: Ui.sp(54 / 1.15)
        readonly property bool isSelected: Ui.page === page
        readonly property bool isEnabled: needsShow ? App.show.exists : true
        opacity: isEnabled ? 1.0 : 0.35
        Behavior on opacity { NumberAnimation { duration: Theme.dur(140) } }

        function activate() { if (isEnabled) sideBar.pageRequested(page) }
        activeFocusOnTab: isEnabled
        onActiveFocusChanged: sideBar.focusedItems += activeFocus ? 1 : -1
        Keys.onSpacePressed: activate()
        Keys.onReturnPressed: activate()
        Keys.onEnterPressed: activate()
        Accessible.role: Accessible.PageTab
        Accessible.name: alert ? qsTr("%1, new errors").arg(label) : label
        Accessible.selected: isSelected
        Accessible.focusable: true
        Accessible.onPressAction: activate()

        Rectangle {
            anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 3; bottomMargin: 3 }
            radius: 12
            color: sideBar.expanded && (si.isSelected || itemHover.hovered) ? Theme.hoverFill : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.dur(140) } }
            FocusRing { shown: si.activeFocus; outset: 0; radius: 12 }
        }

        Rectangle {
            x: 0
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: si.isSelected ? 22 : 0
            radius: 1.5
            color: Theme.accent
            Behavior on height { NumberAnimation { duration: Theme.dur(220); easing.type: Easing.OutCubic } }
        }

        SideBarIcon {
            id: sideIcon
            glyph: si.icon
            active: si.isSelected
            hovered: itemHover.hovered && si.isEnabled
            size: Ui.sp(36 / 1.15)
            x: (sideBar.rail - width) / 2
            anchors.verticalCenter: parent.verticalCenter
        }
        CountBadge {
            anchors { right: sideIcon.right; top: sideIcon.top; margins: -3 }
            count: si.badge
            cap: 9
        }
        Rectangle {
            anchors { right: sideIcon.right; top: sideIcon.top; margins: -1 }
            visible: si.alert && si.badge === 0
            width: Ui.sp(9)
            height: width
            radius: width / 2
            color: Theme.danger
        }
        Text {
            id: labelText
            anchors { left: parent.left; leftMargin: sideBar.rail; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: si.label
            color: si.isSelected ? Theme.textPrimary : itemHover.hovered ? Theme.textPrimary : Theme.textSecondary
            font.pixelSize: Ui.sp(Theme.metadataSize)
            font.weight: si.isSelected ? Font.DemiBold : Font.Medium
            elide: Text.ElideRight
            opacity: sideBar.expanded ? 1.0 : 0.0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.dur(120) } }
        }
        HoverHandler { id: itemHover; onHoveredChanged: if (hovered) sideBar.requestExpand() }
        MouseArea {
            anchors.fill: parent
            cursorShape: si.isEnabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
            onClicked: si.activate()
        }
        AppToolTip {
            text: si.isEnabled ? Ui.tipWithKey(si.label, si.action) : qsTr("Open a show to see its details")
            visible: itemHover.hovered && (!sideBar.expanded || !si.isEnabled || Ui.keyFor(si.action) !== "")
        }
    }

    Column {
        id: topItems
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 10 }
        spacing: 2

        Item {
            width: parent.width
            height: 40
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                x: (sideBar.rail - width) / 2
                iconName: "pin"
                active: sideBar.locked
                hoverColor: sideBar.locked ? Theme.accentMuted : Theme.hoverFill
                iconColor: sideBar.locked ? Theme.textAccent : Theme.textMuted
                iconHoverColor: sideBar.locked ? Theme.textAccent : Theme.textPrimary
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

        SideItem { page: MainWindow.Explore;   icon: "search";   label: qsTr("Explore");   action: "pageSearch" }
        SideItem { page: MainWindow.Details;   icon: "details";  label: qsTr("Details");   action: "pageInfo"; needsShow: true }
        SideItem { page: MainWindow.Library;   icon: "library";  label: qsTr("Library");   action: "pageLibrary"; badge: Ui.newEpisodeShows }
        SideItem { page: MainWindow.Player;    icon: "tv";       label: qsTr("Player");    action: "pagePlayer" }
        SideItem { page: MainWindow.Downloads; icon: "download"; label: qsTr("Downloads"); action: "pageDownloads"; badge: App.downloads.downloading
                   alert: App.downloads.failedForGood > 0 && Ui.page !== MainWindow.Downloads }
    }

    Column {
        id: bottomItems
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 10 }
        spacing: 2
        SideItem { page: MainWindow.History;  icon: "history";     label: qsTr("History");  action: "pageHistory" }
        SideItem { page: MainWindow.Logs;     icon: "scroll-text"; label: qsTr("Logs");     action: "pageLogs"
                   alert: App.logList.errorsUnseen && Ui.page !== MainWindow.Logs }
        SideItem { page: MainWindow.Settings; icon: "settings";    label: qsTr("Settings"); action: "pageSettings" }
    }
}

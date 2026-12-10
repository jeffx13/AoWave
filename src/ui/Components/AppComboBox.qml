pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ComboBox {
    id: comboBox

    property color currentIndexColor: overlay ? Theme.overlayFill : Theme.surfaceAlt
    property int fontSize: Theme.bodySize
    readonly property bool overlay: Ui.inOverlay(comboBox)

    property string placeholderText: ""
    property string displayFormat: ""
    // an entry's index to its font family, so a list of fonts shows each in its own ("" for the app's)
    property var previewFont: null
    readonly property string shownText: displayFormat !== "" ? displayFormat.arg(displayText) : displayText
    readonly property string rowLabel: Ui.labelOf(comboBox)
    Accessible.name: rowLabel || (currentIndex < 0 && placeholderText.length > 0 ? placeholderText : shownText)
    Accessible.description: rowLabel ? shownText : ""

    readonly property int sidePadding: 12
    // the chevron, its margin and a gap before the text
    readonly property int indicatorSpace: Ui.sp(14) + 20

    readonly property real longestEntry: {
        void entryMetrics.font.pixelSize;
        void comboBox.model;
        // a displayText set from outside ("3 selected") counts too
        let widest = Math.max(entryMetrics.advanceWidth(comboBox.placeholderText), entryMetrics.advanceWidth(comboBox.shownText));
        for (let i = 0; i < comboBox.count; ++i)
            widest = Math.max(widest, entryMetrics.advanceWidth(comboBox.displayFormat !== ""
                                                                 ? comboBox.displayFormat.arg(comboBox.textAt(i))
                                                                 : comboBox.textAt(i)));
        return widest;
    }
    FontMetrics {
        id: entryMetrics
        font.family: Ui.fontFamily
        font.pixelSize: Ui.sp(comboBox.fontSize)
    }

    implicitWidth: Math.ceil(longestEntry) + sidePadding * 2 + indicatorSpace
    implicitHeight: Ui.controlHeight
    // set here rather than on the text, so the style's own padding is not added on top
    leftPadding: sidePadding
    rightPadding: indicatorSpace
    focusPolicy: Qt.TabFocus
    Layout.minimumWidth: Math.min(implicitWidth, Ui.sp(100))
    font.family: Ui.fontFamily
    font.pixelSize: Ui.sp(fontSize)
    enabled: count > 0
    opacity: enabled ? 1 : 0.55

    delegate: ItemDelegate {
        id: itemDel
        required property int index
        required property var model

        // an entry the search hides stays in the list at no height, so a pick still goes through the combo box
        readonly property bool matches: listPopup.matches(index)
        readonly property bool lit: listPopup.searchable ? listPopup.pick === index : comboBox.highlightedIndex === index
        width: ListView.view ? ListView.view.width : comboBox.width
        height: matches ? Math.max(Ui.controlHeight, implicitContentHeight + 12) + 2 : 0
        visible: matches
        topInset: 1
        bottomInset: 1
        enabled: typeof itemDel.model.disabled === "undefined" || !itemDel.model.disabled
        opacity: enabled ? 1.0 : 0.5
        onHoveredChanged: if (hovered && listPopup.searchable) listPopup.pick = index

        readonly property bool isCurrent: itemDel.index === comboBox.currentIndex

        contentItem: Text {
            leftPadding: 12
            rightPadding: 12
            text: itemDel.matches ? comboBox.textAt(itemDel.index) : ""
            elide: Text.ElideRight
            color: itemDel.lit ? (comboBox.overlay ? Theme.onOverlay : Theme.textPrimary)
                 : itemDel.isCurrent ? (comboBox.overlay ? Theme.onOverlayAccent : Theme.textAccent)
                 : comboBox.overlay ? Theme.onOverlayMuted : Theme.textPrimary
            font.weight: itemDel.isCurrent ? Font.Medium : Font.Normal
            font.family: (itemDel.matches && comboBox.previewFont && comboBox.previewFont(itemDel.index)) || Ui.fontFamily // uilint: ok a font list shows each font
            font.pixelSize: Ui.sp(comboBox.fontSize)
            verticalAlignment: Text.AlignVCenter
        }

        background: Rectangle {
            color: {
                if (itemDel.lit)
                    return comboBox.overlay ? Theme.overlayFillHover : Theme.accentMuted;
                return itemDel.isCurrent ? comboBox.currentIndexColor : "transparent";
            }
            radius: 8
            Behavior on color {
                ColorAnimation {
                    duration: Theme.dur(90)
                }
            }
        }
    }

    indicator: AppIcon {
        x: comboBox.width - width - 12
        anchors.verticalCenter: parent.verticalCenter
        name: "chevron-down"
        size: Ui.sp(14)
        color: comboBox.down ? (comboBox.overlay ? Theme.onOverlayAccent : Theme.textAccent)
                             : comboBox.overlay ? Theme.onOverlayDim : Theme.textMuted
        rotation: comboBox.down ? 180 : 0
        Behavior on rotation {
            NumberAnimation {
                duration: Theme.dur(150)
                easing.type: Easing.OutCubic
            }
        }
    }

    contentItem: Text {
        id: fieldText
        text: comboBox.currentIndex < 0 && comboBox.placeholderText.length > 0 ? comboBox.placeholderText : comboBox.shownText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        font.family: Ui.fontFamily
        font.pixelSize: Ui.sp(comboBox.fontSize)
        color: comboBox.currentIndex < 0 && comboBox.placeholderText.length > 0
               ? (comboBox.overlay ? Theme.onOverlayDim : Theme.textMuted)
               : comboBox.overlay ? Theme.onOverlay : Theme.textPrimary
    }

    background: FieldBackground {
        focused: comboBox.activeFocus || comboBox.down
        hovered: comboBox.hovered
        FocusRing { shown: comboBox.visualFocus; radius: parent.radius + 3 }
    }

    AppToolTip {
        visible: comboBox.hovered && !comboBox.down && fieldText.truncated
        text: fieldText.text
    }

    // the field's width, flipped above it by Qt when the window has no room below
    popup: Popup {
        id: listPopup
        // long lists get a search box, and the keys move through what it leaves
        readonly property bool searchable: comboBox.count > 12
        readonly property string searchText: searchField.text.trim().toLowerCase()
        property int pick: -1

        function matches(index) {
            return searchText === "" || comboBox.textAt(index).toLowerCase().indexOf(searchText) >= 0
        }
        function step(by) {
            for (let i = pick + by; i >= 0 && i < comboBox.count; i += by)
                if (matches(i)) {
                    pick = i
                    list.positionViewAtIndex(i, ListView.Contain)
                    return
                }
        }
        // through the entry's own click, so the combo box picks it as it does a mouse click
        function choose() {
            if (pick < 0 || !matches(pick)) return
            list.positionViewAtIndex(pick, ListView.Contain)
            const entry = list.itemAtIndex(pick) as AbstractButton
            if (entry) entry.clicked()
        }

        parent: comboBox
        x: 0
        y: comboBox.height + 4
        // as wide as the widest entry, which a narrow field would cut
        width: Math.max(comboBox.width, Math.min(Math.ceil(comboBox.longestEntry) + 24 + padding * 2 + Ui.sp(Theme.scrollbarGutter),
                                                 Ui.appWidth > 0 ? Ui.appWidth - margins * 2 : comboBox.width))
        implicitHeight: Math.min(contentItem.implicitHeight + padding * 2, Math.max(80, Ui.appHeight * 0.6))
        margins: 12
        padding: 6
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        onAboutToShow: {
            searchField.text = ""
            pick = comboBox.currentIndex
            list.placed = false
        }

        enter: Transition {
            ParallelAnimation {
                NumberAnimation {
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Theme.dur(150)
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    property: "scale"
                    from: 0.95
                    to: 1.0
                    duration: Theme.dur(150)
                    easing.type: Easing.OutCubic
                }
            }
        }
        exit: Transition {
            NumberAnimation {
                property: "opacity"
                from: 1
                to: 0
                duration: Theme.dur(100)
            }
        }

        contentItem: ColumnLayout {
            spacing: 6
            AppTextField {
                id: searchField
                visible: listPopup.searchable
                focus: listPopup.searchable
                Layout.fillWidth: true
                fontSize: comboBox.fontSize
                placeholderText: qsTr("Search")
                showClearButton: true
                onTextChanged: {
                    listPopup.pick = -1
                    listPopup.step(1)
                    list.positionViewAtBeginning()
                }
                Keys.onDownPressed: listPopup.step(1)
                Keys.onUpPressed: listPopup.step(-1)
                Keys.onReturnPressed: listPopup.choose()
                Keys.onEnterPressed: listPopup.choose()
                Keys.onEscapePressed: listPopup.close()
            }
            ListView {
                id: list
                // opened at the current entry, once the list has its height
                property bool placed: false
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitHeight: contentHeight
                model: comboBox.popup.visible ? comboBox.delegateModel : null
                clip: true
                currentIndex: comboBox.highlightedIndex
                highlightMoveDuration: 0
                ScrollBar.vertical: AppScrollBar {}
                onHeightChanged: {
                    if (placed || height <= 0 || count === 0) return
                    placed = true
                    positionViewAtIndex(Math.max(0, comboBox.currentIndex), ListView.Center)
                }
            }
        }

        background: Rectangle {
            color: comboBox.overlay ? Theme.overlayScrim : Theme.surfaceRaised
            border.color: comboBox.overlay ? Theme.overlayFillActive : Theme.borderStrong
            border.width: 1
            radius: 12
        }
    }
}

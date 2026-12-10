pragma ComponentBehavior: Bound
import QtQuick
import App

CoverFace {
    id: look
    required property ShowItem control
    readonly property bool hot: control.named && control.hovered && !control.selecting
    readonly property bool counted: control.unseen > 0
    readonly property bool picking: control.selecting || control.selected
    sign: marks.list
    // the letters pale as the brush comes over them, or they would be gone for a moment
    nameInk: Qt.tint(look.pal.text, Qt.alpha(look.pal.chosenInk, brush.run))
    noteInk: Qt.tint(look.pal.sub, Qt.alpha(look.pal.chosenInk, brush.run))

    Loader {
        id: brush
        property real run: 0
        x: look.control.foot.x - Ui.sp(8)
        y: look.control.framed + Ui.sp(2)
        active: look.hot || run > 0
        // every letter stands on solid ink, its torn edge lies outside them
        sourceComponent: InkStroke {
            id: stroke
            readonly property Item words: look.control.foot
            width: words.width + Ui.sp(16)
            // read as the brush comes down, and again as another size wraps the words anew
            function fit() { if (down) height = words.childrenRect.y + words.childrenRect.height + Ui.sp(5) }
            readonly property bool down: look.hot
            onDownChanged: fit()
            onWidthChanged: Qt.callLater(fit)
            name: "cover"
            rim: Ui.sp(24)
            ink: look.pal.chosen
            run: 0
            onRunChanged: brush.run = run
            Behavior on run { NumberAnimation { duration: Theme.dur(140); easing.type: Easing.OutCubic } }
            Component.onCompleted: { fit(); run = Qt.binding(() => look.hot ? 1 : 0) }
        }
    }
    Loader {
        anchors { fill: parent; margins: Ui.sp(16) }
        active: look.control.bare && !look.control.named
        sourceComponent: Text {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: look.control.showTitle
            wrapMode: Text.Wrap
            elide: Text.ElideRight
            maximumLineCount: 6
            color: look.pal.text
            font.pixelSize: Ui.tp(look.width < Ui.tp(150) ? 19 : 24)
            fontSizeMode: Text.Fit
            minimumPixelSize: Ui.tp(Theme.captionSize)
        }
    }

    // most covers bear no sign at all
    Loader {
        id: marks
        readonly property Item list: (item as CoverMarks)?.list ?? null
        anchors.fill: parent
        active: look.counted || look.control.libraryType >= 0 || look.control.done || look.control.fresh || look.picking
        sourceComponent: CoverMarks {
            list: kept
            Item {
                id: kept
                visible: look.counted || look.control.libraryType >= 0 || look.control.done
                anchors { right: parent.right; top: parent.top; rightMargin: Ui.sp(6); topMargin: Ui.sp(6) }
                width: Math.max(Ui.sp(26), count.visible ? count.implicitWidth + Ui.sp(14) : 0)
                height: Ui.sp(26)
                InkStroke { anchors.fill: parent; rotation: -2; name: "square-2"; rim: Ui.sp(6); ink: "#f7f1e5" }
                InkStroke { anchors { fill: parent; margins: Ui.sp(1.5) } rotation: -2; name: "square-1"; rim: Ui.sp(5); ink: "#111317" }
                Text { id: count; visible: look.counted; anchors.centerIn: parent; text: look.control.unseen; color: "#f7f1e5"; font.pixelSize: Ui.tp(Theme.captionSize) }
                AppIcon { visible: !look.counted; anchors.centerIn: parent; name: look.control.done ? "check" : Ui.libraryTypeIcons[look.control.libraryType] ?? "library"; size: Ui.sp(14); color: "#f7f1e5" }
            }
            Item {
                visible: look.control.fresh && !look.picking
                x: -Ui.sp(8)
                // below the count where a small poster has no room for both
                y: kept.visible && x + word.x + word.width > kept.x + Ui.sp(5) ? kept.y + kept.height + Ui.sp(3) : -Ui.sp(8)
                width: word.implicitWidth + Ui.sp(18)
                height: Ui.sp(28)
                rotation: -5
                InkStroke { anchors.fill: parent; name: "square-2"; rim: Ui.sp(6); ink: look.pal.primary }
                Text { id: word; anchors.centerIn: parent; text: qsTr("New"); color: "#fbf3e4"; font.pixelSize: Ui.tp(Theme.captionSize) }
            }
            Item {
                visible: look.picking
                x: -Ui.sp(8)
                y: -Ui.sp(8)
                width: Ui.sp(30)
                height: width
                Rectangle { visible: !look.control.selected; anchors { fill: parent; margins: Ui.sp(1) } color: look.pal.paper }
                InkStroke { visible: !look.control.selected; anchors { fill: parent; margins: Ui.sp(1) } name: "frame-1"; rim: Ui.sp(7); ink: look.pal.text }
                Tinted { visible: look.control.selected; anchors.fill: parent; rotation: -5; source: "qrc:/App/resources/themes/ink/square-1.webp"; ink: look.pal.primary }
                Tinted { visible: look.control.selected; anchors { fill: parent; margins: Ui.sp(4) } source: "qrc:/App/resources/themes/ink/tick.svg"; ink: "#ffffff" }
            }
        }
    }
}

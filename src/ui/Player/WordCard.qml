pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    readonly property Lookup card: root.player.subtitles.lookup
    property real maximumHeight: Infinity
    readonly property bool overlay: Ui.inOverlay(root)
    readonly property color textColor: overlay ? Theme.onOverlay : Theme.textPrimary
    readonly property color mutedColor: overlay ? Theme.onOverlayMuted : Theme.textSecondary
    readonly property color faintColor: overlay ? Theme.onOverlayDim : Theme.textMuted
    readonly property color accentColor: overlay ? Theme.onOverlayAccent : Theme.textAccent
    readonly property bool onSentence: card.page === "sentence"
    readonly property string source: (card.pages.find(page => page.key === card.page) ?? { label: "" }).label
    readonly property string wordFamily: card.family || Ui.fontFamily

    implicitWidth: Ui.sp(430)
    implicitHeight: Math.ceil(Math.min(maximumHeight, content.anchors.margins * 2 + head.implicitHeight + pages.implicitHeight
                                       + (hints.visible ? hints.implicitHeight + content.spacing : 0) + content.spacing * 2
                                       + (onSentence ? sentence.implicitHeight : answer.wanted)))
    Accessible.role: Accessible.Pane
    Accessible.name: card.word

    PopupBack { anchors.fill: parent; kind: "box"; strength: 0.97 }
    // keeps presses and the wheel from the video behind
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onWheel: wheel => wheel.accepted = true
    }

    ColumnLayout {
        id: content
        anchors { fill: parent; margins: Ui.sp(14) }
        spacing: Ui.sp(9)

        RowLayout {
            id: head
            Layout.fillWidth: true
            spacing: Ui.sp(9)
            Text {
                Layout.maximumWidth: head.width * 0.55
                text: root.card.word
                textFormat: Text.PlainText
                color: root.textColor
                font.family: root.wordFamily // uilint: ok the language's own font
                font.pixelSize: Ui.tp(Theme.headingSize)
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                text: root.card.reading
                textFormat: Text.PlainText
                color: root.mutedColor
                font.family: root.wordFamily // uilint: ok the language's own font
                font.pixelSize: Ui.tp(Theme.metadataSize)
                elide: Text.ElideRight
            }
            IconButton {
                variant: root.overlay ? "overlay" : ""
                iconName: "volume-2"
                tip: qsTr("Hear the word")
                focusPolicy: Qt.NoFocus
                onClicked: root.card.speak(root.player.volume)
            }
            IconButton {
                variant: root.overlay ? "overlay" : ""
                iconName: "x"
                tip: qsTr("Close")
                focusPolicy: Qt.NoFocus
                onClicked: root.card.close()
            }
        }

        Segmented {
            id: pages
            Layout.fillWidth: true
            activeFocusOnTab: false
            parts: root.card.pages
            current: root.card.page
            onPicked: key => root.card.page = key
        }

        Item {
            id: answer
            // a list knows its height only while it is shown, and an answer still to come needs some
            readonly property real wanted: root.card.state === Lookup.Found ? list.contentHeight : Ui.sp(76)
            visible: !root.onSentence
            Layout.fillWidth: true
            Layout.fillHeight: true

            AppSpinner {
                anchors.centerIn: parent
                visible: root.card.state === Lookup.Asking
                running: visible
                width: Ui.sp(34)
                height: width
                color: root.accentColor
            }
            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width
                visible: root.card.state === Lookup.Nothing || root.card.state === Lookup.Failed
                spacing: Ui.sp(8)
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: root.card.state === Lookup.Failed ? qsTr("%1 did not answer").arg(root.source) : qsTr("No entry for “%1”").arg(root.card.word)
                    color: root.mutedColor
                    font.pixelSize: Ui.tp(Theme.bodySize)
                }
                AppButton {
                    Layout.alignment: Qt.AlignHCenter
                    visible: root.card.state === Lookup.Failed
                    compact: true
                    secondary: true
                    text: qsTr("Try again")
                    onClicked: root.card.retry()
                }
            }
            ListView {
                id: list
                anchors.fill: parent
                visible: root.card.state === Lookup.Found
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.card.senses
                spacing: Ui.sp(5)
                ScrollBar.vertical: AppScrollBar {}
                header: Text {
                    visible: root.card.form !== ""
                    width: list.width
                    height: visible ? implicitHeight + Ui.sp(5) : 0
                    text: root.card.form
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: root.mutedColor
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
                delegate: ColumnLayout {
                    id: sense
                    required property var modelData
                    required property int index
                    width: ListView.view.width - Ui.sp(Theme.scrollbarGutter)
                    spacing: Ui.sp(3)

                    Text {
                        Layout.fillWidth: true
                        Layout.topMargin: sense.index > 0 ? Ui.sp(6) : 0
                        visible: sense.modelData.word !== ""
                        text: [sense.modelData.word, sense.modelData.reading].filter(part => part !== "").join("  ")
                        textFormat: Text.PlainText
                        color: root.textColor
                        font.family: root.wordFamily // uilint: ok the language's own font
                        font.pixelSize: Ui.tp(Theme.metadataSize)
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: sense.modelData.kind !== ""
                        text: sense.modelData.kind
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: root.accentColor
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Ui.sp(9)
                        Text {
                            Layout.alignment: Qt.AlignTop
                            Layout.preferredWidth: Ui.sp(15)
                            text: sense.modelData.number
                            color: root.faintColor
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                        Text {
                            Layout.fillWidth: true
                            text: sense.modelData.meaning
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: root.textColor
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                    }
                    Examples { Layout.fillWidth: true; Layout.leftMargin: Ui.sp(24); rows: sense.modelData.examples }
                }
                footer: Examples { width: list.width - Ui.sp(Theme.scrollbarGutter); topPadding: Ui.sp(5); rows: root.card.examples }
            }
        }

        ColumnLayout {
            id: sentence
            visible: root.onSentence
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Ui.sp(5)

            Text {
                Layout.fillWidth: true
                // line breaks suit the subtitle's width, not this one
                text: Ui.escapeHtml(root.card.sentence.slice(0, root.card.from).replace(/\n/g, " "))
                      + "<font color='" + root.accentColor + "'>" + Ui.escapeHtml(root.card.sentence.substr(root.card.from, root.card.length)) + "</font>"
                      + Ui.escapeHtml(root.card.sentence.slice(root.card.from + root.card.length).replace(/\n/g, " "))
                textFormat: Text.StyledText
                wrapMode: Text.Wrap
                color: root.textColor
                font.family: root.wordFamily // uilint: ok the language's own font
                font.pixelSize: Ui.tp(Theme.bodySize)
            }
            Text {
                Layout.topMargin: Ui.sp(6)
                visible: root.card.other !== ""
                text: qsTr("Your other subtitle")
                color: root.faintColor
                font.pixelSize: Ui.tp(Theme.captionSize)
            }
            Text {
                Layout.fillWidth: true
                visible: root.card.other !== ""
                text: root.card.other.replace(/\n/g, " ")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: root.textColor
                font.family: root.card.otherFamily || Ui.fontFamily // uilint: ok the language's own font
                font.pixelSize: Ui.tp(Theme.bodySize)
            }
            Text {
                Layout.topMargin: Ui.sp(6)
                visible: root.card.translatable
                text: qsTr("Machine translation")
                color: root.faintColor
                font.pixelSize: Ui.tp(Theme.captionSize)
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.card.translation || root.card.trouble
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: root.card.translation !== "" ? root.textColor : root.mutedColor
                font.pixelSize: Ui.tp(Theme.bodySize)
            }
            AppButton {
                visible: root.card.translatable && root.card.translation === ""
                compact: true
                secondary: true
                enabled: !root.card.translating
                text: root.card.translating ? qsTr("Translating…") : root.card.trouble !== "" ? qsTr("Try again") : qsTr("Translate")
                onClicked: root.card.translate()
            }
            Item { Layout.fillHeight: true }
        }

        Text {
            id: hints
            visible: !root.card.inList
            Layout.fillWidth: true
            text: [qsTr("← → other dictionary"), qsTr("P sound"), qsTr("Esc close")].join("    ")
            color: root.faintColor
            font.pixelSize: Ui.tp(Theme.captionSize)
            wrapMode: Text.Wrap
        }
    }

    component Examples: Column {
        id: examples
        property var rows: []
        property bool unfolded: false
        visible: rows.length > 0
        height: visible ? implicitHeight : 0
        spacing: Ui.sp(3)
        onRowsChanged: unfolded = false

        AbstractButton {
            id: fold
            focusPolicy: Qt.NoFocus
            hoverEnabled: true
            text: examples.rows.length === 1 ? qsTr("Example") : qsTr("%1 examples").arg(examples.rows.length)
            onClicked: examples.unfolded = !examples.unfolded
            contentItem: Row {
                spacing: Ui.sp(4)
                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: examples.unfolded ? "chevron-down" : "chevron-right"
                    size: Ui.sp(13)
                    color: foldLabel.color
                }
                Text {
                    id: foldLabel
                    text: fold.text
                    color: fold.hovered ? root.textColor : root.faintColor
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
            }
            Place.pointer: Qt.PointingHandCursor
        }
        Repeater {
            model: examples.unfolded ? examples.rows : []
            delegate: Column {
                id: example
                required property var modelData
                width: examples.width
                bottomPadding: Ui.sp(3)
                Text {
                    width: parent.width
                    text: example.modelData.text
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: root.textColor
                    font.family: root.wordFamily // uilint: ok the language's own font
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
                Text {
                    width: parent.width
                    visible: text !== ""
                    text: example.modelData.meaning
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: root.mutedColor
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
            }
        }
    }
}

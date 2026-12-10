pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: showItem

    property alias showTitle: titleText.text
    property alias showCover: coverImage.source
    property alias image: imageClip
    property real  aspectRatio: Ui.coverAspect
    property int   libraryType: -1
    readonly property real typeBadgeBottom: libraryType >= 0 ? libraryBadge.y + libraryBadge.height : 0
    property string badgeText: ""
    property string byline: ""
    // the figure the list is sorted by, or a video's plays
    property string figureText: ""
    property string figureIcon: "play"
    property string uploadedText: ""
    property bool bylineLink: false

    signal imageClicked(var mouse)
    signal playClicked()
    signal addClicked()
    signal bylineClicked()

    property bool showAddAction: true

    Accessible.role: Accessible.ListItem
    Accessible.name: [showTitle, badgeText, libraryType >= 0 ? Ui.libraryTypeNames[libraryType] : ""].filter(part => part).join(", ")

    readonly property bool isHovered: restingHover.hovered
    HoverHandler { id: restingHover; cursorShape: Qt.PointingHandCursor }

    component CoverPill: Rectangle {
        id: pill
        property alias text: pillLabel.text
        property string iconName: ""
        property bool room: true
        readonly property real iconSpace: iconName !== "" ? pillIcon.width + pillRow.spacing : 0
        visible: text !== "" && room && opacity > 0.01
        width: Math.min(pillLabel.implicitWidth + iconSpace + 14, parent.width - 16)
        height: pillLabel.implicitHeight + 6
        radius: height / 2
        color: Theme.surface
        border.color: Theme.accent
        border.width: 1
        Behavior on opacity { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }

        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: 4

            AppIcon {
                id: pillIcon
                visible: pill.iconName !== ""
                anchors.verticalCenter: parent.verticalCenter
                name: pill.iconName
                size: Math.round(pillLabel.font.pixelSize * 0.75)
                color: pillLabel.color
            }
            Text {
                id: pillLabel
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, pill.width - 14 - pill.iconSpace)
                elide: Text.ElideRight
                color: Theme.textPrimary
                font.pixelSize: Ui.sp(Theme.compactSize)
                font.weight: Font.Medium
            }
        }
    }

    Rectangle {
        anchors { fill: parent; margins: 5; topMargin: 10; bottomMargin: 1 }
        radius: 10
        color: Theme.isLight ? Qt.alpha("black", 0.10) : Qt.alpha("black", 0.32)
        opacity: showItem.isHovered ? 1 : 0.35
        Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
    }
    Rectangle {
        anchors { fill: parent; margins: 5 }
        color: showItem.isHovered ? Theme.surfaceRaised : Theme.surface
        radius: 9
        transform: Translate {
            y: showItem.isHovered ? -3 : 0
            Behavior on y { NumberAnimation { duration: Theme.dur(200); easing.type: Easing.OutCubic } }
        }
        Behavior on color { ColorAnimation { duration: Theme.dur(180) } }

        Rectangle {
            id: imageClip
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
                margins: 2
            }
            height: width * showItem.aspectRatio
            radius: 8
            clip: true
            color: Theme.surface

            CoverImage {
                id: coverImage
                anchors.fill: parent
                scale: showItem.isHovered ? 1.025 : 1.0
                opacity: status === Image.Ready ? 1.0 : 0.0
                Behavior on scale {
                    NumberAnimation { duration: Theme.dur(350); easing.type: Easing.OutCubic }
                }
                Behavior on opacity {
                    NumberAnimation { duration: Theme.dur(320); easing.type: Easing.OutCubic }
                }
            }

            Loader {
                anchors.fill: parent
                // a cover reads Null until its load starts too, which would build this for every card
                active: coverImage.status === Image.Error
                        || coverImage.status === Image.Null && String(coverImage.source) === ""
                sourceComponent: Rectangle {
                    color: Theme.surfaceAlt
                    AppIcon {
                        anchors.centerIn: parent
                        name: "tv"
                        size: Math.round(parent.width * 0.3)
                        color: Theme.textMuted
                    }
                }
            }

            Rectangle {
                id: skeleton
                anchors.fill: parent
                visible: coverImage.status === Image.Loading
                color: Theme.surfaceAlt
                clip: true

                Rectangle {
                    width: skeleton.width * 0.6
                    height: skeleton.height
                    rotation: 12
                    transformOrigin: Item.Center
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.5; color: Qt.alpha(Theme.textPrimary, 0.10) }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                    NumberAnimation on x {
                        from: -skeleton.width * 0.6
                        to: skeleton.width
                        duration: 1150
                        loops: Animation.Infinite
                        running: skeleton.visible && showItem.visible && !Theme.reduceMotion
                    }
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                opacity: showItem.isHovered ? 1.0 : 0.0
                Behavior on opacity {
                    NumberAnimation { duration: Theme.dur(300); easing.type: Easing.OutCubic }
                }
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.6; color: "transparent" }
                    GradientStop { position: 1.0; color: Theme.overlayScrimMid }
                }
            }

            Rectangle {
                width: parent.width * 0.7
                height: parent.height * 0.4
                radius: parent.radius
                anchors {
                    top: parent.top
                    left: parent.left
                }
                opacity: showItem.isHovered ? 0.08 : 0.0
                Behavior on opacity {
                    NumberAnimation { duration: Theme.dur(400); easing.type: Easing.OutCubic }
                }
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.inkLight }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Rectangle {
                anchors {
                    bottom: parent.bottom
                    left: parent.left
                    right: parent.right
                    leftMargin: parent.width * 0.15
                    rightMargin: parent.width * 0.15
                }
                height: 2
                radius: 1
                color: Theme.accent
                opacity: showItem.isHovered ? 0.8 : 0.0
                Behavior on opacity {
                    NumberAnimation { duration: Theme.dur(250); easing.type: Easing.OutCubic }
                }
            }

            Rectangle {
                visible: showItem.libraryType >= 0
                anchors {
                    top: parent.top
                    right: parent.right
                    topMargin: 3
                    rightMargin: 3
                }
                width: libraryBadge.width + 14
                height: libraryBadge.height + 10
                radius: libraryBadge.radius + 5
                color: libraryBadge.typeColor
                opacity: showItem.isHovered ? 0.38 : 0.20
                Behavior on opacity { NumberAnimation { duration: Theme.dur(250) } }
            }

            Rectangle {
                id: libraryBadge
                visible: showItem.libraryType >= 0

                readonly property color typeColor: Theme.libraryTypeColor(showItem.libraryType)

                anchors {
                    top: parent.top
                    right: parent.right
                    topMargin: 8
                    rightMargin: 8
                }

                implicitWidth: badgeRow.implicitWidth + 18
                height: badgeRow.implicitHeight + 8
                radius: height / 2
                color: Theme.surface
                border.color: typeColor
                border.width: 1

                scale: showItem.isHovered ? 1.08 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.dur(250); easing.type: Easing.OutCubic } }

                Row {
                    id: badgeRow
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        width: 8
                        height: 8
                        radius: 4
                        color: libraryBadge.typeColor
                        anchors.verticalCenter: parent.verticalCenter

                        Rectangle {
                            anchors.centerIn: parent
                            width: 4
                            height: 4
                            radius: 2
                            color: "white"
                            opacity: 0.55
                        }
                    }

                    Text {
                        text: showItem.libraryType >= 0 ? Ui.libraryTypeNames[showItem.libraryType] : ""
                        color: Theme.textPrimary
                        font.pixelSize: Ui.sp(Theme.captionSize)
                        font.weight: Font.Medium
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            CoverPill {
                id: latestPill
                text: showItem.badgeText
                opacity: showItem.showAddAction && showItem.isHovered ? 0.0 : 1.0
                anchors { bottom: parent.bottom; left: parent.left; bottomMargin: 8; leftMargin: 8 }
            }

            CoverPill {
                text: showItem.figureText
                iconName: showItem.figureIcon
                room: x > latestPill.x + latestPill.width + 4
                opacity: showItem.isHovered ? 0.0 : 1.0
                anchors { bottom: parent.bottom; right: parent.right; bottomMargin: 8; rightMargin: 8 }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: Qt.PointingHandCursor
                onClicked: (mouse) => showItem.imageClicked(mouse)
            }

            Item {
                anchors.fill: parent
                property bool hovered: playBtnArea.containsMouse || addBtnArea.containsMouse
                opacity: showItem.isHovered ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors { right: parent.right; bottom: parent.bottom; rightMargin: 8; bottomMargin: 8 }
                    width: 40
                    height: 40
                    radius: 20
                    color: playBtnArea.containsMouse ? Theme.accentLight : Theme.accent
                    scale: showItem.isHovered ? 1.0 : 0.7
                    Behavior on scale { NumberAnimation { duration: Theme.dur(220); easing.type: Easing.OutCubic } }

                    AppIcon {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 1
                        name: "play"
                        size: 18
                        color: Theme.accentInk
                    }

                    MouseArea {
                        id: playBtnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: showItem.playClicked()
                    }
                    Loader {
                        active: playBtnArea.containsMouse
                        sourceComponent: AppToolTip { parent: playBtnArea; text: qsTr("Play"); visible: true }
                    }
                }

                Rectangle {
                    visible: showItem.showAddAction
                    anchors { left: parent.left; bottom: parent.bottom; leftMargin: 8; bottomMargin: 8 }
                    width: 32
                    height: 32
                    radius: 16
                    color: addBtnArea.containsMouse ? Theme.accent : Theme.surface
                    border.color: Theme.accent
                    border.width: 1
                    scale: showItem.isHovered ? 1.0 : 0.7
                    Behavior on scale { NumberAnimation { duration: Theme.dur(220); easing.type: Easing.OutCubic } }

                    AppIcon {
                        anchors.centerIn: parent
                        name: "plus"
                        size: 18
                        color: addBtnArea.containsMouse ? Theme.accentInk : Theme.textPrimary
                    }

                    MouseArea {
                        id: addBtnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: showItem.addClicked()
                    }
                    Loader {
                        active: addBtnArea.containsMouse
                        sourceComponent: AppToolTip {
                            parent: addBtnArea
                            text: showItem.libraryType >= 0 ? qsTr("Change type") : qsTr("Add to library")
                            visible: true
                        }
                    }
                }
            }
        }

        Text {
            id: titleText
            anchors {
                top: imageClip.bottom
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                topMargin: 6
                leftMargin: 6
                rightMargin: 6
                bottomMargin: subtitleText.visible ? subtitleText.implicitHeight + 8 : 4
            }
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignTop
            font.pixelSize: Ui.sp(Theme.bodySize)
            color: showItem.isHovered ? Theme.textPrimary : Theme.textSecondary
            Behavior on color {
                ColorAnimation { duration: Theme.dur(200) }
            }
            transform: Translate {
                y: showItem.isHovered ? -2 : 0
                Behavior on y {
                    NumberAnimation { duration: Theme.dur(250); easing.type: Easing.OutCubic }
                }
            }
            clip: true

            MouseArea {
                id: titleArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: (mouse) => showItem.imageClicked(mouse)
            }

            Loader {
                active: titleArea.containsMouse && titleText.truncated
                sourceComponent: AppToolTip { parent: titleText; text: titleText.text; visible: true }
            }
        }

        Text {
            id: subtitleText
            visible: text !== ""
            anchors { left: parent.left; right: uploadedLabel.visible ? uploadedLabel.left : parent.right
                      bottom: parent.bottom; leftMargin: 6; rightMargin: 6; bottomMargin: 4 }
            text: showItem.byline
            elide: Text.ElideRight
            horizontalAlignment: uploadedLabel.visible ? Text.AlignLeft : Text.AlignHCenter
            font.pixelSize: Ui.sp(Theme.metadataSize)
            font.underline: bylineArea.containsMouse
            color: bylineArea.containsMouse ? Theme.textPrimary : Theme.textMuted

            MouseArea {
                id: bylineArea
                visible: showItem.bylineLink
                x: subtitleText.horizontalAlignment === Text.AlignLeft ? 0 : (subtitleText.width - width) / 2
                width: Math.min(subtitleText.contentWidth, subtitleText.width)
                height: subtitleText.height
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: showItem.bylineClicked()
            }
        }

        Text {
            id: uploadedLabel
            visible: text !== "" && subtitleText.visible
            anchors { right: parent.right; rightMargin: 6; baseline: subtitleText.baseline }
            text: showItem.uploadedText
            font.pixelSize: Ui.sp(Theme.metadataSize)
            color: Theme.textMuted
        }
    }
}
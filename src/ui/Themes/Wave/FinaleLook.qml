pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Finale control
    Rectangle { anchors.fill: parent; color: "#0b1626" }
    Stage {
        id: sky
        anchors.fill: parent
        folder: "wave"
        running: look.control.visible && Theme.alive && !Theme.reduceMotion
        onPaint: t => Scenes.finale(sky, t)
    }
    Rectangle {
        Place.slip: true
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Ui.sp(52) }
        width: Math.min(parent.width - Ui.sp(60), words.implicitWidth + Ui.sp(60))
        height: words.implicitHeight + Ui.sp(38)
        color: "#f2fbf4e2"
        border { width: 2; color: "#14233b" }
        Rectangle { anchors { fill: parent; margins: Ui.sp(6) } color: "transparent"; border { width: 1; color: "#5914233b" } }
        ColumnLayout {
            id: words
            anchors.centerIn: parent
            width: parent.width - Ui.sp(60)
            spacing: Ui.sp(4)
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("The end")
                color: Theme.slip.soft
                font.pixelSize: Ui.tp(Theme.bodySize)
            }
            Text {
                Layout.fillWidth: true
                Layout.maximumWidth: Ui.sp(900)
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
                text: look.control.show.title ?? ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Theme.slip.text
                font.pixelSize: Ui.tp(text.length > 34 ? 28 : 40)
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                visible: text !== ""
                text: look.control.sum
                color: Theme.slip.soft
                font.pixelSize: Ui.tp(Theme.bodySize)
            }
            Row {
                visible: look.control.services.length > 0
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Ui.sp(10)
                spacing: Ui.sp(8)
                Repeater {
                    model: 10
                    ScoreMark {
                        id: mark
                        finale: look.control
                        width: Ui.sp(42)
                        height: width
                        onGivenChanged: if (given) strike.restart()
                        SequentialAnimation {
                            id: strike
                            PropertyAction { target: mark; property: "scale"; value: Theme.reduceMotion ? 1 : 1.7 }
                            PauseAnimation { duration: Theme.dur(mark.index * 28) }
                            NumberAnimation { target: mark; property: "scale"; to: 1; duration: Theme.dur(150); easing.type: Easing.InQuad }
                        }
                        background: Rectangle {
                            radius: width / 2
                            color: mark.given ? "#b8321c" : mark.hot ? "#e9d2b0" : "#fbf4e2"
                            border { width: 1.5; color: mark.given ? "#b8321c" : "#14233b" }
                            Rectangle {
                                visible: mark.given
                                anchors { fill: parent; margins: 3 }
                                radius: width / 2
                                color: "transparent"
                                border { width: 1; color: "#fff4dc" }
                            }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: mark.index + 1
                            color: mark.given ? "#fff4dc" : "#14233b"
                            font.pixelSize: Ui.tp(Theme.nameSize)
                        }
                        FocusRing { shown: mark.activeFocus; radius: width / 2 }
                    }
                }
            }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Ui.sp(12)
                spacing: Ui.sp(10)
                AppButton {
                    visible: !!look.control.show.genre
                    iconName: "search"
                    text: qsTr("More like this")
                    onClicked: look.control.more()
                }
                AppButton {
                    secondary: true
                    iconName: "x"
                    text: qsTr("Close")
                    focus: true
                    onClicked: look.control.close()
                }
            }
        }
    }
}

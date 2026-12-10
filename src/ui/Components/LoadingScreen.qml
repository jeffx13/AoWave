pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Item {
    id: loadingScreen
    visible: loading

    signal cancelled()
    property bool cancellable: false
    property bool loading: false
    property bool cancelling: false

    Rectangle {
        anchors.fill: parent
        color: Theme.isLight ? Theme.surface : Theme.scrim
        opacity: Theme.isLight ? 0.55 : 0.5
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: (wheel) => wheel.accepted = true
    }

    ColumnLayout {
        anchors.centerIn: parent
        spacing: 6

        ShaderEffect {
            id: wave
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Ui.sp(150)
            Layout.preferredHeight: Ui.sp(96)
            // the shader's uniforms
            property real time: 0
            readonly property real aspect: height > 0 ? width / height : 1
            readonly property real flow: 0
            readonly property real foam: 1.0
            readonly property color colorA: Theme.accent
            readonly property color colorB: Theme.accent2
            readonly property vector4d tintA: Qt.vector4d(colorA.r, colorA.g, colorA.b, colorA.a)
            readonly property vector4d tintB: Qt.vector4d(colorB.r, colorB.g, colorB.b, colorB.a)
            fragmentShader: "qrc:/App/src/ui/shaders/wave.frag.qsb"
            blending: true

            Timer {
                interval: 33
                repeat: true
                running: wave.visible && loadingScreen.loading && !Theme.reduceMotion
                onTriggered: wave.time = (wave.time + interval / 1000) % 3600
            }
        }

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: (loadingScreen.cancelling ? qsTr("Cancelling") : qsTr("Loading")) + dots.trail
            color: Theme.textPrimary
            font.pixelSize: Ui.sp(Theme.bodySize)
            font.weight: Font.Medium
        }

        AppButton {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 6
            text: qsTr("Cancel")
            secondary: true
            visible: loadingScreen.cancellable
            onClicked: loadingScreen.cancel()
        }
    }

    function cancel() {
        loadingScreen.cancelling = true
        loadingScreen.cancelled()
    }
    Shortcut {
        sequence: "Esc"
        enabled: loadingScreen.visible && loadingScreen.cancellable && !loadingScreen.cancelling
                 && !(loadingScreen.Window.activeFocusItem instanceof TextInput)
        onActivated: loadingScreen.cancel()
    }

    Timer {
        id: dots
        property int count: 0
        // under Reduce motion the dots hold still as one ellipsis
        readonly property string trail: Theme.reduceMotion ? "…" : ".".repeat(count)
        interval: 420
        repeat: true
        running: loadingScreen.loading && !Theme.reduceMotion
        onTriggered: count = (count + 1) % 4
    }

    onLoadingChanged: if (loading) { cancelling = false; dots.count = 0 }
}

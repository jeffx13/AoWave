import QtQuick

Rectangle {
    height: width
    radius: width / 2
    border { width: 1; color: "#8f8a94" }
    gradient: Gradient {
        GradientStop { position: 0; color: "#fffdf6" }
        GradientStop { position: 0.55; color: "#efe3e0" }
        GradientStop { position: 1; color: "#b9b9cf" }
    }
    Rectangle { x: parent.width * 0.24; y: parent.height * 0.18; width: parent.width * 0.26; height: width * 0.8; radius: width / 2; color: "white" }
}

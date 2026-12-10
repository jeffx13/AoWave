import QtQuick

Item {
    id: cut
    property color fill: "#fffdf8"
    property color edge: "#1b1718"
    property real rim: 0
    // the corners, round from the top left; e lies between the last and the first
    property point a: Qt.point(0, 0)
    property point b: Qt.point(width, 0)
    property point c: Qt.point(width, height)
    property point d: Qt.point(0, height)
    property point e: a
    ShaderEffect {
        readonly property size area: Qt.size(cut.width, cut.height)
        readonly property point a: cut.a
        readonly property point b: cut.b
        readonly property point c: cut.c
        readonly property point d: cut.d
        readonly property point e: cut.e
        readonly property real rim: cut.rim
        readonly property color fill: cut.fill
        readonly property color edge: cut.edge
        anchors { fill: parent; margins: -2 }
        fragmentShader: "qrc:/App/src/ui/shaders/manga_cut.frag.qsb"
    }
}

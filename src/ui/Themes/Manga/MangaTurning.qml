import QtQuick

// an open magazine's gutter, and the leaf that turns over it from its right half to its left
Item {
    id: turning
    // which halves show a page
    property bool verso: true
    property bool recto: true
    // the two sides of the leaf, and how far over it is
    property Item facing: null
    property Item behind: null
    property real t: 0
    property bool turns: facing !== null
    Rectangle {
        visible: turning.verso
        x: 560
        width: 40
        height: 850
        gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#00000000" } GradientStop { position: 1; color: "#4d1b1718" } }
    }
    Rectangle {
        visible: turning.recto
        x: 600
        width: 40
        height: 850
        gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#4d1b1718" } GradientStop { position: 1; color: "#00000000" } }
    }
    ShaderEffectSource { id: frontLeaf; visible: false; width: 600; height: 850; sourceItem: turning.facing; mipmap: true }
    ShaderEffectSource { id: backLeaf; visible: false; width: 600; height: 850; sourceItem: turning.behind; mipmap: true }
    ShaderEffect {
        visible: turning.turns
        y: -80
        width: 1200
        height: 1010
        readonly property var front: frontLeaf
        readonly property var back: backLeaf
        readonly property real t: turning.t
        readonly property size area: Qt.size(width, height)
        readonly property size page: Qt.size(600, 850)
        fragmentShader: "qrc:/App/src/ui/shaders/manga_leaf.frag.qsb"
    }
}

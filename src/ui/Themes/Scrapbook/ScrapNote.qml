import QtQuick

// the torn sides of its picture are partly see-through
ScrapPic {
    name: "note"
    dim: "slate"
    halo: dark ? 0.6 : 0
    rim: Qt.vector4d(34, 26, 34, 26)
    cut: Qt.vector4d(0.1, 0.2, 0.1, 0.2)
}

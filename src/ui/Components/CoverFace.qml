import QtQuick

// a theme's signs sit in a cover's corners, nothing across it
Skin {
    // the one that tells which list the show is on
    property Item sign: null
    property color nameInk: Theme.textPrimary
    property color noteInk: Theme.textMuted
}

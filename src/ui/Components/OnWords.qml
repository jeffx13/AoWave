import QtQuick

// lies over the words of its text alone, not over the room beside them
Item {
    readonly property Text words: parent as Text
    readonly property real spare: Math.max(0, words.width - words.leftPadding - words.rightPadding - words.contentWidth)
    x: words.leftPadding + (words.effectiveHorizontalAlignment === Text.AlignRight ? spare : words.effectiveHorizontalAlignment === Text.AlignHCenter ? spare / 2 : 0)
    y: words.topPadding
    width: words.contentWidth
    height: words.contentHeight
}

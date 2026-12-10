import QtQuick

QtObject {
    // the page, what lies on it, menus and messages, a tint for tracks and rows, the side bar
    property color paper
    property color card
    property color raised
    property color tint
    property color deep
    property color deepInk
    property color text
    property color soft
    property color sub
    // hairlines and outlines
    property color line
    property color key
    // between the rows of a list, where that is ruled in a colour of its own
    property color rule: line
    // how far something is, what is picked, the button that acts
    property color accent
    property color chosen
    property color chosenInk
    property color primary
    property color primaryInk
    property color link
    // a small thing that is on, such as an icon over the video
    property color lit
    property color gold
    property color good
    property color bad
    property color warn
    property color info
    property color scrim
    // behind a count and written on it, and the line round the bell's
    property color badge: primary
    property color badgeInk: primaryInk
    property color badgeRim: "transparent"
    // the same of new episodes, and the bell's entry of those
    property color newsBadge: badge
    property color newsBadgeInk: badgeInk
    property color news: link
}

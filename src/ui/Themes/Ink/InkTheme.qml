import QtQuick

Measures {
    name: "ink"
    label: "Ink"

    day: Shades {
        paper: "#f0e9dc"; card: "#f6f0e4"; raised: "#f8f3e8"; tint: "#e3dac9"; deep: "#121419"; deepInk: "#efe8da"
        text: "#15171c"; soft: "#2a2723"; sub: "#39332a"; line: "#2615171c"; key: "#15171c"
        accent: "#15171c"; chosen: "#15171c"; chosenInk: "#f7f1e5"; primary: "#b8301f"; primaryInk: "#ffffff"
        link: "#a3271b"; lit: "#a3271b"; gold: "#15171c"; good: "#2f5a3c"; bad: "#a3271b"; warn: "#7d500f"; info: "#2f4256"
        scrim: "#c7f0e9dc"
    }
    night: Shades {
        paper: "#171719"; card: "#1f1f21"; raised: "#212123"; tint: "#2b2b2d"; deep: "#0a0a0b"; deepInk: "#efe8da"
        text: "#e6e1d5"; soft: "#dad5c9"; sub: "#cdc7ba"; line: "#26e6e1d5"; key: "#e6e1d5"
        accent: "#e6e1d5"; chosen: "#e0dace"; chosenInk: "#17181b"; primary: "#c63f2d"; primaryInk: "#ffffff"
        link: "#ee8a75"; lit: "#ee8a75"; gold: "#e6e1d5"; good: "#9fc7a6"; bad: "#ee8a75"; warn: "#e0b060"; info: "#bcc9d6"
        scrim: "#c7171719"
    }
    film: Shades {
        paper: "#0e0f12"; card: "#1b1c20"; raised: "#1b1c20"; tint: "#2b2b2d"; deep: "#0a0a0b"; deepInk: "#efe8da"
        text: "#f1ede3"; soft: "#e2ddd1"; sub: "#d6d1c6"; line: "#22ffffff"; key: "#f1ede3"
        accent: "#f1ede3"; chosen: "#ece6d9"; chosenInk: "#15161a"; primary: "#cf4431"; primaryInk: "#ffffff"
        link: "#f0917f"; lit: "#f0917f"; gold: "#f1ede3"; good: "#9fc7a6"; bad: "#f0917f"; warn: "#e0b060"; info: "#bcc9d6"
    }

    veil: "#0a0b0d"
    lead: 8
    underline: "text"
    plainRows: true
    turn: 290
    vanish: 900
    secrets: [
        { id: "i-word", name: qsTr("Living words"), riddle: qsTr("Write what you wish to see") },
        { id: "i-moon", name: qsTr("Moonrise"), riddle: qsTr("A circle is more than a circle") },
        { id: "i-tiger", name: qsTr("The tiger"), riddle: qsTr("Write the king of beasts") },
        { id: "i-dragon", again: true, name: qsTr("The dragon's eyes"), riddle: qsTr("It cannot see you yet") },
        { id: "i-fortune", name: qsTr("Fortune sticks"), riddle: qsTr("Let chance pick your evening") },
        { id: "i-plum", name: qsTr("Plum blossoms"), riddle: qsTr("Count the cold days on a branch") },
        { id: "i-bamboo", name: qsTr("Tall bamboo"), riddle: qsTr("See a show through to the end") },
        { id: "i-parade", calls: true, name: qsTr("Frolicking animals") }
    ]

    pageTop { tall: 214; slim: 96; left: 44; foot: 36; low: 206; lowLeft: 32; lowFoot: 34; browse: 264; lid: true; lists: -6 }
    cover { inset: 3 }
    badge { picture: "square-1.webp" }
    menu { unrolls: true; caps: true }
    toast {
        top: true; stacked: "cover"; right: 150; below: 32; side: 20; size: 18; coverWide: 62; coverHigh: 88
        apart: 14; tilt: 1.6; plain: true
    }
    dialog { wide: 460; title: 22; gap: 22; end: 6 }
    details {
        tall: 262; coverWide: 180; coverTop: 158; coverShape: 1.433; gap: 28; words: 262; title: 37; apart: 22
        chips: 12; beside: 300; under: 5; ruled: true; boxWide: 70; boxHigh: 64; boxGap: 14; pickPad: 0
        row { drawn: true; high: 49; gap: 0; above: 9 }
    }
    trackers { gap: 22; side: 20; top: 15; off: 1; even: true }
    history { tall: 186; days: true; under: true; indent: 34; row: 92; face: 82; gap: 40; day: 54; button: 134 }
    statistics { chart: 276; figure: 32 }
    downloads {
        side: 268; gap: 22; title: 34; above: 18; head: 56; headTop: 4; name: 20; coverY: 4; row: 45; words: 270
        figures: 220; bar: 12; doneBar: false; tick: true
    }
    settings {
        swatch: 122; swatchName: 18
        list { wide: 296; left: 40; row: 38; rule: 18 }
        tile { gapX: 40; gapY: 14; framed: true; mark: "square-2.webp" }
        storage { high: 26; gap: 4; key: 14; side: 0 }
    }
    player { listName: 20 }
}

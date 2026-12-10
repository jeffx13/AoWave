import QtQuick

Measures {
    name: "scrapbook"
    label: "Scrapbook"

    day: Shades {
        paper: "#f3ead8"; card: "#fffdf6"; raised: "#fffaee"; tint: "#e7dcc5"; deep: "#3a5030"; deepInk: "#fbf5e6"
        text: "#352c24"; soft: "#4a3f33"; sub: "#5d4f3b"; line: "#33352c24"; key: "#61352c24"; rule: "#807fb0d8"
        accent: "#2c6cb2"; chosen: "#ffd650"; chosenInk: "#352c24"; primary: "#c53720"; primaryInk: "#fffdf6"
        link: "#b5321d"; lit: "#b5321d"; gold: "#bf8a1f"; good: "#2a6b46"; bad: "#b5321d"; warn: "#855410"; info: "#2a65a6"
        scrim: "#8c1a1208"; badgeRim: "#fffdf6"
    }
    night: Shades {
        paper: "#221c19"; card: "#40382f"; raised: "#352d27"; tint: "#4b4137"; deep: "#26331f"; deepInk: "#f4ead9"
        text: "#f4ead9"; soft: "#e4d9c6"; sub: "#d3c6b0"; line: "#2bfff3e0"; key: "#55fff1da"; rule: "#4d8fb8d6"
        accent: "#5fa8ea"; chosen: "#f0c23e"; chosenInk: "#352c24"; primary: "#be3c27"; primaryInk: "#fffdf6"
        link: "#ff9d84"; lit: "#f0c23e"; gold: "#f0c23e"; good: "#8fd3aa"; bad: "#ff9d84"; warn: "#f0c23e"; info: "#8fc4f2"
        scrim: "#8c1a1208"; badgeRim: "#fffdf6"
    }
    // shades on a coloured card, which needs stronger inks than the page
    slipDay: Shades {
        paper: "#f1e4c5"; card: "#fffdf6"; raised: "#fffaee"; tint: "#e3d3b0"; deep: "#3a5030"; deepInk: "#fbf5e6"
        text: "#2c231b"; soft: "#3b3126"; sub: "#463a2b"; line: "#40352c24"; key: "#61352c24"; rule: "#807fb0d8"
        accent: "#1f4f86"; chosen: "#ffd650"; chosenInk: "#352c24"; primary: "#c53720"; primaryInk: "#fffdf6"
        link: "#84190d"; lit: "#84190d"; gold: "#7a5208"; good: "#1b4b30"; bad: "#84190d"; warn: "#5f3b08"; info: "#1c4679"
    }
    slipNight: Shades {
        paper: "#3c3327"; card: "#57493a"; raised: "#352d27"; tint: "#4b4137"; deep: "#26331f"; deepInk: "#f4ead9"
        text: "#f8f0e2"; soft: "#efe5d5"; sub: "#e6dccb"; line: "#33fff3e0"; key: "#55fff1da"; rule: "#4d8fb8d6"
        accent: "#8fc4f2"; chosen: "#f0c23e"; chosenInk: "#352c24"; primary: "#be3c27"; primaryInk: "#fffdf6"
        link: "#ffbfae"; lit: "#f5d069"; gold: "#f5d069"; good: "#a9e3bf"; bad: "#ffbfae"; warn: "#f5d069"; info: "#abd5fb"
    }

    veil: "#000000"
    signs: 20
    filmAround: true
    turn: 560
    vanish: 950
    stamp: 300
    tally: true
    secrets: [
        { id: "s-album", calls: true, name: qsTr("Everything falls out") },
        { id: "s-both", name: qsTr("Both strips"), riddle: qsTr("What holds a cover can let go twice") },
        { id: "s-shake", name: qsTr("Impatient photographer"), riddle: qsTr("A picture comes sooner to a restless hand") },
        { id: "s-jar", name: qsTr("Out it hops"), riddle: qsTr("The glass does not mind a rough hand") },
        { id: "s-mend", name: qsTr("Good as new"), riddle: qsTr("Cut it out, then think again") },
        { id: "s-first", name: qsTr("The first leaf"), riddle: qsTr("Every album begins somewhere") },
        { id: "s-post", name: qsTr("Post for you"), riddle: qsTr("Catch the post at the top of a page before it goes") },
        { id: "s-theatre", calls: true, name: qsTr("Paper theatre") }
    ]

    pageTop {
        tall: 130; left: 30; foot: 26; low: 126; lowLeft: 34; counted: true; lid: true; edge: true
        listsLeft: 28
    }
    cover { inset: 6; insetShare: 0.07; side: 6; centred: true; framed: !Theme.night }
    selection { flat: true }
    menu { unrolls: true }
    toast { stacked: "always"; tilt: 3 }
    dialog { wide: 460; side: 31; quickSide: 31 }
    choice { size: 18; high: 43; pad: 34 }
    details {
        coverTop: 106; coverShape: 1.418; words: 224; beside: 302
        clear: 122; over: 14; under: 7; facts: true; margin: 1240; end: 110; shotName: 32; shotAbove: 9; shotGap: 25; photos: true; note: 300
        calm: true; boxGap: 8; pickHigh: 66; pickGap: 8; pickPad: 0
        row { drawn: true; high: 38; gap: 7; above: 2 }
    }
    trackers { headed: true }
    player { rail: 26 }
    history { days: true; foot: 24; above: 10; row: 100; face: 87; day: 55; slip: true }
    statistics { album: true; chart: 246; centred: true; paired: true; coverWide: 41; coverHigh: 56; row: 57; bareRow: 44 }
    downloads {
        side: 170; gap: 14; topped: true; above: 30; head: 53; headTop: 9; coverX: 18; coverY: 14
        coverWide: 80; coverHigh: 113; row: 40; left: 116; right: 20; words: 218; figures: 218; button: 112; bar: 18
        doneBar: false; done: 32; calls: true; slip: true
    }
    settings {
        list { wide: 262; left: 30; right: 0; field: 28; rule: 9; over: 14 }
        sheet { side: 22; top: 12; foot: 10; inside: true }
        tile { gapX: 22; gapY: 40; left: 16; high: 64; over: 24; slip: true }
        storage { high: 26; gap: 0; key: 20; side: 0; pad: 4 }
    }
}

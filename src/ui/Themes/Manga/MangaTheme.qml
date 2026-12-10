import QtQuick

Measures {
    name: "manga"
    label: "Manga"

    day: Shades {
        paper: "#fbf9f3"; card: "#fffdf8"; raised: "#fffdf8"; tint: "#ebe7dd"; deep: "#1b1718"; deepInk: "#fffdf8"
        text: "#1b1718"; soft: "#2e2829"; sub: "#463d3f"; line: "#381b1718"; key: "#1b1718"
        accent: "#00a0e9"; chosen: "#ffe200"; chosenInk: "#1b1718"; primary: "#e60012"; primaryInk: "#fffdf8"
        link: "#1b1718"; lit: "#e60012"; gold: "#1b1718"; good: "#0a6e36"; bad: "#c4000f"; warn: "#8a5200"; info: "#006a9e"
        scrim: "#9e1b1718"; badge: "#00a0e9"; badgeInk: "#1b1718"; newsBadge: "#e5007f"; newsBadgeInk: "#ffffff"; news: "#e5007f"
    }
    night: Shades {
        paper: "#1c191b"; card: "#2b2629"; raised: "#2b2629"; tint: "#3a3438"; deep: "#100e0f"; deepInk: "#fffdf8"
        text: "#f7f1e6"; soft: "#e6dfd5"; sub: "#cbc1bf"; line: "#33f7f1e6"; key: "#f7f1e6"
        accent: "#00a0e9"; chosen: "#f5d800"; chosenInk: "#1b1718"; primary: "#e60012"; primaryInk: "#fffdf8"
        link: "#f7f1e6"; lit: "#f5d800"; gold: "#f7f1e6"; good: "#5fd08a"; bad: "#ff7a7e"; warn: "#ffc04d"; info: "#5cc3f0"
        scrim: "#9e1b1718"; badge: "#00a0e9"; badgeInk: "#1b1718"; newsBadge: "#e5007f"; newsBadgeInk: "#ffffff"; news: "#e5007f"
    }
    slipNight: day

    underline: "#00a0e9"
    // an issue is held open where a message would lie on it, so messages wait
    property bool crowded: false
    switchWide: 66
    turn: 420
    stamp: 690
    vanish: 900
    veil: "#0f0c0d"
    signs: 22
    secrets: [
        { id: "m-crack", name: qsTr("Cover damage"), riddle: qsTr("Do not poke the covers") },
        { id: "m-colour", name: qsTr("The first draft"), riddle: qsTr("Every colour hides a drawing") },
        { id: "m-tsuzuku", name: qsTr("To be continued"), riddle: qsTr("Leave before the end") },
        { id: "m-wall", name: qsTr("The last wall"), riddle: qsTr("Some runners cannot stop") },
        { id: "m-splash", name: qsTr("Splash page"), riddle: qsTr("Let the pages choose") },
        { id: "m-back", name: qsTr("The back cover"), riddle: qsTr("Read to the very end") },
        { id: "m-spine", name: qsTr("Old news"), riddle: qsTr("Pull one off the shelf") },
        { id: "m-extra", calls: true, name: qsTr("Extra! Extra!") },
        { id: "m-gomu", calls: true, name: qsTr("Rubber") }
    ]

    pageTop { tall: 110; left: 30; foot: 14; low: 118; lowLeft: 28; lowFoot: 16; beside: 22; browse: 290; lists: -46; listsLeft: 28 }
    cover { face: 0.82; side: 5; framed: true; pokes: true }
    badge { picture: "tag.svg"; news: "news.svg"; newsOut: 0.1 }
    selection { dark: true; flat: true }
    menu { drop: 7; pops: 0.55; caps: true }
    toast { stacked: "cover"; lean: 1.2; across: true; plain: true; slip: true }
    dialog { wide: 528 }
    heading { plate: true; left: 12; right: 18; above: 3; below: 4 }
    details {
        coverWide: 160; coverTop: 90; coverTurn: -1.2; gap: 32; words: 137; plates: true; low: 198
        beside: 296; facts: true; margin: 1310; lines: 2; boxWide: 78; boxHigh: 68; boxGap: 12
        row { drawn: true; high: 47; gap: 9; cell: 50; right: 12; turn: -0.6; score: 27 }
        named { drawn: true; left: 21; lap: 17; above: 1 }
    }
    trackers { gap: 22; side: 18; top: 13; off: 1; rim: 2 }
    balloons {
        drawn: true; across: 904; gap: 26
        each { face: 66; wide: 620; side: 27; above: 13; below: 11 }
        best { face: 86; wide: 720; side: 38; above: 22; below: 18; size: 23 }
    }
    history { days: true; side: 28; foot: 16; above: 12; row: 161; face: 150; day: 0; columns: 4 }
    statistics { album: true; chart: 284; figure: 32; mainFigure: 42; first: 1.55; gap: -15; ranks: true }
    downloads {
        side: 240; gap: 14; short: true; title: 32; topped: true; tools: 69; toolsFoot: 4; above: 20; head: 56
        headTop: 0; headLeft: 66; name: 21; coverY: 0; coverWide: 50; drawn: true; row: 67; left: 129; right: 8
        words: 208; figures: 190; button: 126; bar: 12; doneBar: false; says: true; percent: 23
    }
    settings {
        list { wide: 290; left: 18; right: 16; said: true }
        sheet { side: 19; top: 6; foot: 6 }
        tile { gapX: 20; gapY: 13; left: 13; right: 13; high: 58; apart: 30 }
        storage { high: 26; gap: 0; side: 19 }
    }
    player { row: 49; head: 46; over: 36; play: 1.33 }
}

pragma ComponentBehavior: Bound
import QtQuick
import App
import "../scene.js" as Scene

Item {
    id: wonder
    // rain snow carp swallows petals tiger horse moon, or circle birds wave upright zigzag
    property string kind
    property rect area

    readonly property string what: ({ circle: "moon", wave: "carp", upright: "bamboo", zigzag: "mountains" })[kind] ?? kind
    readonly property real life: ({ rain: 8, snow: 9.5, carp: 7.5, swallows: 6.5, birds: 6.5, petals: 8, tiger: 6.5, horse: 4.6, moon: 9, bamboo: 8, mountains: 8.5 })[what] ?? 6
    // seconds since it woke
    property real t
    readonly property color ink: Theme.night ? "#e8e3d7" : "#101014"
    readonly property real middle: area.x + area.width / 2
    readonly property real centre: area.y + area.height / 2
    readonly property int way: middle < width / 2 ? 1 : -1

    function ease(a, b) { const k = Math.max(0, Math.min(1, (t - a) / (b - a))); return k * k * (3 - 2 * k) }
    function sound() {
        const one = ({ rain: ["drop", 0.8, 1], snow: ["chime", 1.3, 0.7], carp: ["splash", 1.1, 0.8], swallows: ["wings", 1.2, 1],
                       birds: ["wings", 1, 1], petals: ["rustle", 1.2, 0.8], tiger: ["thunder", 0.55, 0.5], horse: ["gallop", 1, 1], moon: ["chime", 0.8, 0.8],
                       bamboo: ["rustle", 0.8, 1], mountains: ["whoosh", 0.7, 0.8] })[what]
        if (one) Sounds.play(one[0], one[1], one[2])
    }

    opacity: Math.min(1, (life - t) / 1.2)
    NumberAnimation on t { from: 0; to: wonder.life; duration: wonder.life * 1000; onFinished: wonder.destroy() } // uilint: ok something alive for some seconds
    Component.onCompleted: sound()
    Connections { target: Theme; function onAliveChanged() { if (!Theme.alive) wonder.destroy() } }

    Loader {
        anchors.fill: parent
        sourceComponent: ({ moon: moon, rain: sky, snow: sky, swallows: flock, birds: flock, carp: carp, tiger: tiger,
                            horse: horse, petals: petals, bamboo: bamboo, mountains: mountains })[wonder.what] ?? null
    }

    Component {
        id: flock
        Item {
            id: birds
            readonly property bool ordered: wonder.what === "birds"
            Repeater {
                model: birds.ordered ? 7 : 11
                InkSprite {
                    id: bird
                    required property int index
                    readonly property bool other: index % 3 === 1
                    readonly property int side: index % 2 === 0 ? 1 : -1
                    readonly property int rank: Math.ceil(index / 2)
                    readonly property real late: birds.ordered ? rank * 0.16 : Scene.rnd(index) * 0.9
                    readonly property real since: Math.max(0, wonder.t - late)
                    readonly property real speed: birds.ordered ? 165 : 105 + Scene.rnd(index + 1) * 130
                    readonly property real rise: birds.ordered ? 0.36 : 0.15 + Scene.rnd(index + 2) * 0.9
                    readonly property real swoop: birds.ordered ? 9 : 26 + Scene.rnd(index + 3) * 42
                    function at(s: real): point {
                        const fan = birds.ordered ? Qt.point(-Ui.sp(rank * 68) * wonder.way, side * Ui.sp(rank * 40)) : Qt.point((Scene.rnd(index + 4) - 0.5) * wonder.area.width, (Scene.rnd(index + 5) - 0.5) * wonder.area.height)
                        return Qt.point(wonder.middle + fan.x + wonder.way * Ui.sp(speed) * (s + 0.12 * s * s),
                                        wonder.centre + fan.y - Ui.sp(speed * rise) * s + Math.sin(s * 2.1 + index) * Ui.sp(swoop))
                    }
                    readonly property point here: at(since)
                    readonly property point soon: at(since + 0.05)
                    readonly property real heading: Math.atan2(soon.y - here.y, soon.x - here.x) * 180 / Math.PI
                    name: other ? "magic-swallow2" : "magic-swallow"
                    ink: wonder.ink
                    width: Ui.sp(birds.ordered ? 122 - rank * 8 : 84 + Scene.rnd(index + 6) * 92)
                    x: here.x - width / 2
                    y: here.y - height / 2
                    appear: Math.min(1, since / 0.45)
                    // the two poses are painted flying at -96 and 132 degrees
                    rotation: heading - (other ? -96 : 132)
                    transform: Scale {
                        origin.x: bird.width / 2
                        origin.y: bird.height / 2
                        xScale: bird.other ? 1 - 0.34 * Math.abs(Math.sin(bird.since * 9 + bird.index)) : 1
                    }
                }
            }
        }
    }

    Component {
        id: carp
        Item {
            id: water
            readonly property real x0: wonder.middle + wonder.way * (Ui.sp(95) * wonder.t - wonder.area.width * 0.3)
            readonly property real y0: Math.max(Ui.sp(130), Math.min(wonder.height - Ui.sp(150), wonder.centre)) + Math.sin(wonder.t * 1.5) * Ui.sp(44)
            Repeater {
                model: 7
                Tinted {
                    required property int index
                    readonly property real born: index * 0.75
                    readonly property real age: Math.max(0, wonder.t - born)
                    readonly property real at: wonder.middle + wonder.way * (Ui.sp(95) * born - wonder.area.width * 0.3)
                    visible: age > 0 && age < 2.6
                    width: Ui.sp(210) * (0.4 + age * 0.9)
                    height: width * 110 / 268
                    x: at - width / 2
                    y: water.y0 - Math.sin(wonder.t * 1.5) * Ui.sp(44) + Math.sin(born * 1.5) * Ui.sp(44) + Ui.sp(34) - height / 2
                    source: "qrc:/App/resources/themes/ink/ripples.webp"
                    ink: wonder.ink
                    opacity: Math.min(1, 1.3 * (1 - age / 2.6))
                }
            }
            InkSprite {
                id: fish
                name: "magic-carp"
                ink: wonder.ink
                solid: 0.45
                width: Ui.sp(370)
                x: water.x0 - width / 2
                y: water.y0 - height / 2
                appear: Math.min(1, wonder.t / 1.1)
                origin: Qt.point(0.8, 0.15)
                wave: 0.035
                waves: 0.9
                head: -1
                phase: wonder.t * 7
                // painted swimming up and to the right
                transform: [
                    Rotation { origin.x: fish.width / 2; origin.y: fish.height / 2; angle: 46 + Math.cos(wonder.t * 1.5) * 16 },
                    Scale { origin.x: fish.width / 2; xScale: wonder.way }
                ]
            }
        }
    }

    Component {
        id: tiger
        Item {
            InkSprite {
                name: "magic-tiger"
                ink: wonder.ink
                paper: Theme.night ? "#1b1b1d" : "#f4eee2"
                solid: 1
                width: Ui.sp(330)
                x: Math.max(0, Math.min(wonder.width - width, wonder.middle - width / 2)) + Math.sin(wonder.t * 2.3) * Ui.sp(9)
                y: Math.max(Ui.sp(20), Math.min(wonder.height - height - Ui.sp(10), wonder.centre - height / 2)) - Math.abs(Math.sin(wonder.t * 4.6)) * Ui.sp(9)
                appear: Math.min(1, wonder.t / 1.3)
                origin: Qt.point(0.62, 0.45)
                scale: 0.72 + 0.5 * wonder.ease(0.3, 5.6)
                transformOrigin: Item.Bottom
                rotation: Math.sin(wonder.t * 2.3) * 1.2
            }
        }
    }

    Component {
        id: horse
        Item {
            id: run
            readonly property real wide: Ui.sp(430)
            function at(s: real): real { return wonder.middle + wonder.way * (Ui.sp(150) * s + Ui.sp(62) * s * s) }
            Repeater {
                model: 26
                Tinted {
                    required property int index
                    readonly property real born: 0.2 + index * 0.15
                    readonly property real age: wonder.t - born
                    visible: age > 0 && age < 0.9
                    width: Ui.sp(34 + Scene.rnd(index) * 62) * (0.6 + age)
                    height: width * 0.66
                    x: run.at(born) - wonder.way * (Ui.sp(70 + Scene.rnd(index + 1) * 90) + age * Ui.sp(60)) - width / 2
                    y: runner.y + runner.height * 0.86 - age * Ui.sp(70) * Scene.rnd(index + 2) + age * age * Ui.sp(60) - height / 2
                    source: "qrc:/App/resources/themes/ink/" + (index % 3 === 0 ? "splash-2" : "splash-1") + ".webp"
                    ink: wonder.ink
                    rotation: -wonder.way * (20 + Scene.rnd(index + 3) * 50)
                    opacity: 0.85 * (1 - age / 0.9)
                }
            }
            InkHorse {
                id: runner
                t: wonder.t * 15 / 11
                ink: wonder.ink
                width: run.wide
                x: run.at(wonder.t) - width / 2
                y: Math.max(0, Math.min(wonder.height - height, wonder.centre - height / 2))
                appear: Math.min(1, wonder.t / 0.5)
                origin: Qt.point(0.8, 0.3)
                transform: Scale { origin.x: runner.width / 2; xScale: wonder.way }
            }
        }
    }

    Component {
        id: petals
        Item {
            Repeater {
                model: 56
                InkSprite {
                    id: petal
                    required property int index
                    readonly property bool whole: index < 26
                    readonly property real late: Scene.rnd(index) * 2.2
                    readonly property real since: Math.max(0, wonder.t - late)
                    readonly property real throwX: (Scene.rnd(index + 1) - 0.5) * Ui.sp(560)
                    readonly property real throwY: -Ui.sp(80 + Scene.rnd(index + 2) * 260)
                    readonly property real out: 1 - Math.exp(-since * 2.2)
                    readonly property real startX: wonder.area.x + Scene.rnd(index + 3) * wonder.area.width
                    readonly property real startY: wonder.area.y + Scene.rnd(index + 4) * wonder.area.height
                    name: "magic-blossoms"
                    from: Qt.rect((index % 4) * 0.25, 0, 0.25, 1)
                    solid: 1
                    ink: "#8e1f2c"
                    paper: index % 5 === 0 ? "#f6d3d0" : "#e5868c"
                    width: Ui.sp(whole ? 36 + Scene.rnd(index + 5) * 40 : 17 + Scene.rnd(index + 5) * 13)
                    x: startX + throwX * out + Ui.sp(34) * since + Math.sin(since * 2.3 + index) * Ui.sp(26) - width / 2
                    y: startY + throwY * out * Math.exp(-since * 0.5) + Ui.sp(24 + Scene.rnd(index + 6) * 40) * since * since * 0.55 - height / 2
                    visible: wonder.t > late
                    appear: Math.min(1, since / 0.3)
                    rotation: index * 47 + since * (Scene.rnd(index + 7) - 0.5) * 260
                    transform: Scale {
                        origin.x: petal.width / 2
                        xScale: petal.whole ? 0.75 + 0.25 * Math.cos(petal.since * 2 + petal.index) : Math.cos(petal.since * 4 + petal.index)
                    }
                }
            }
        }
    }

    Component {
        id: sky
        Item {
            id: weather
            readonly property bool snows: wonder.what === "snow"
            ShaderEffect {
                anchors.fill: parent
                property size px: Qt.size(width, height)
                property real t: wonder.t
                property real kind: weather.snows ? 1 : 0
                property real much: (weather.snows ? 0.5 : 0.55) * wonder.ease(0, 2.2)
                property real wind: weather.snows ? 0.1 : -0.16
                property point moon
                property real radius: 0
                property real night: Theme.night ? 1 : 0
                property real foot: 0
                property color ink: weather.snows ? (Theme.night ? "#808b919e" : "#80989da8") : (Theme.night ? "#b9c2d4" : "#2a3040")
                opacity: wonder.ease(0, 1.4)
                fragmentShader: "qrc:/App/src/ui/shaders/ink_sky.frag.qsb"
            }
            Repeater {
                model: weather.snows ? 0 : 36
                Tinted {
                    required property int index
                    readonly property real born: 0.7 + index * 0.17
                    readonly property real age: wonder.t - born
                    visible: age > 0 && age < 0.9
                    width: Ui.sp(26) + age * Ui.sp(80)
                    height: width * 90 / 268
                    x: Scene.rnd(index) * wonder.width - width / 2
                    y: wonder.height * (0.45 + 0.55 * Scene.rnd(index + 40)) - height / 2
                    source: "qrc:/App/resources/themes/ink/ripples.webp"
                    ink: Theme.night ? "#cfd6e4" : "#232838"
                    opacity: 0.7 * (1 - age / 0.9)
                }
            }
        }
    }

    Component {
        id: moon
        ShaderEffect {
            property size px: Qt.size(width, height)
            property real t: wonder.t
            property real kind: 2
            property real much: 0
            property real wind: 0
            property real radius: Math.max(Ui.sp(52), Math.min(Ui.sp(140), Math.max(wonder.area.width, wonder.area.height) * 0.42))
            property point moon: Qt.point(wonder.middle, wonder.centre + (1 - wonder.ease(0, 4)) * radius * 1.7)
            property real night: Theme.night ? 1 : 0
            property real foot: 0
            property color ink: Theme.night ? "#05060a" : "#141722"
            // thin by day, so that the words over it stay readable
            opacity: (Theme.night ? 0.8 : 0.3) * wonder.ease(0, 1.8) * (1 - wonder.ease(wonder.life - 2.4, wonder.life))
            fragmentShader: "qrc:/App/src/ui/shaders/ink_sky.frag.qsb"
        }
    }

    Component {
        id: bamboo
        Item {
            id: grove
            readonly property real tall: Math.max(Ui.sp(260), Math.min(wonder.area.y + wonder.area.height - Ui.sp(10), wonder.area.height * 1.2))
            readonly property real foot: Math.max(tall, wonder.area.y + wonder.area.height)
            component Culm: Item {
                id: culm
                required property real high
                required property real lean
                property real late: 0
                property real thick: 1
                readonly property real grown: high * wonder.ease(late, late + 2.4)
                readonly property real piece: Ui.sp(300) * thick
                rotation: lean + Math.sin(wonder.t * 1.3 + late * 4) * 0.9
                transformOrigin: Item.Bottom
                Item {
                    y: -culm.grown
                    width: 1
                    height: culm.grown
                    Repeater {
                        model: Math.ceil(culm.high / culm.piece)
                        Item {
                            id: joint
                            required property int index
                            readonly property real under: index * culm.piece
                            readonly property real shows: Math.max(0, Math.min(culm.piece, culm.grown - under))
                            y: culm.grown - under - shows
                            x: -width / 2
                            width: Ui.sp(44) * culm.thick * (1 - index * 0.12)
                            height: shows
                            clip: true
                            Tinted {
                                y: joint.shows - culm.piece
                                width: joint.width
                                height: culm.piece
                                source: "qrc:/App/resources/themes/ink/stem-" + (1 + Math.abs(joint.index + Math.round(culm.lean * 3)) % 4) + ".webp"
                                ink: wonder.ink
                            }
                        }
                    }
                }
                Repeater {
                    model: Math.floor(culm.high / (culm.piece / 3))
                    Tinted {
                        id: leaf
                        required property int index
                        readonly property real up: (index + 1) * culm.piece / 3
                        readonly property int side: index % 2 === 0 ? 1 : -1
                        readonly property real out: Math.max(0, Math.min(1, (culm.grown - up) / Ui.sp(90)))
                        visible: index > 0 && out > 0
                        width: Ui.sp(70 + Scene.rnd(index + culm.lean) * 90) * culm.thick
                        height: width * 228 / 300
                        x: side > 0 ? -Ui.sp(6) : -width + Ui.sp(6)
                        y: -up - height * 0.2
                        source: "qrc:/App/resources/themes/ink/leaves-" + (1 + index % 2) + ".webp"
                        ink: wonder.ink
                        transform: [
                            Scale { origin.x: leaf.side > 0 ? 0 : leaf.width; origin.y: leaf.height * 0.2; xScale: leaf.out; yScale: leaf.out },
                            Rotation { origin.x: leaf.side > 0 ? 0 : leaf.width; origin.y: leaf.height * 0.2; angle: leaf.side * (Math.sin(wonder.t * 2.2 + leaf.index * 1.7) * 3 - 8 * (1 - leaf.out)) }
                        ]
                    }
                }
            }
            Culm { x: wonder.middle; y: grove.foot; high: grove.tall; lean: (Scene.rnd(3) - 0.5) * 4 }
            Culm { x: wonder.middle + Ui.sp(46); y: grove.foot; high: grove.tall * 0.72; lean: 6; late: 0.5; thick: 0.66 }
            Culm { x: wonder.middle - Ui.sp(34); y: grove.foot; high: grove.tall * 0.5; lean: -8; late: 0.9; thick: 0.5 }
        }
    }

    Component {
        id: mountains
        Item {
            id: range
            readonly property real wide: Math.max(Ui.sp(760), wonder.area.width * 1.7)
            readonly property real start: Math.max(-Ui.sp(60), Math.min(wonder.width - wide + Ui.sp(60), wonder.middle - wide / 2))
            InkSprite {
                name: "magic-mountains"
                ink: wonder.ink
                width: range.wide
                x: range.start
                y: wonder.area.y + wonder.area.height - height * 0.72 + Ui.sp(26) * (1 - wonder.ease(0, 2.4))
                appear: Math.min(1, wonder.t / 2.2)
                origin: Qt.point(0.5, 0.6)
            }
            ShaderEffect {
                x: range.start
                y: wonder.area.y + wonder.area.height - height * 0.6
                width: range.wide
                height: Ui.sp(190)
                property size px: Qt.size(width, height)
                property real t: wonder.t
                property real kind: 3
                property real much: 0.95 * wonder.ease(0.6, 2.8)
                property real wind: 0.2
                property point moon
                property real radius: 1
                property real night: 0
                property real foot: 0
                property color ink: Theme.pal.paper
                fragmentShader: "qrc:/App/src/ui/shaders/ink_sky.frag.qsb"
            }
        }
    }
}

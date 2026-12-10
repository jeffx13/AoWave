pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property Item control
    readonly property var shots: {
        const seen = App.show.episodes.stills
        return seen.length < 3 ? [String(App.show.detailCover)] : [0.36, 0.6, 0.27].map(at => seen[Math.floor(seen.length * at)])
    }
    readonly property bool poster: shots.length === 1
    MangaPoster {
        visible: look.poster && look.shots[0] !== ""
        x: Ui.sp(20)
        boxWide: Ui.sp(300)
        boxHigh: Ui.sp(450)
        source: look.poster ? look.shots[0] : ""
    }
    Repeater {
        model: look.poster ? 0 : look.shots.length
        delegate: MangaPane {
            required property int index
            x: -Ui.sp(48)
            y: Ui.sp([0, 192, 406][index])
            width: Ui.sp(390)
            height: Ui.sp([178, 200, 114][index])
            rotation: [-1, 0, 1][index]
            source: look.shots[index]
            cut: Qt.size(780, [356, 400, 228][index])
            light: Theme.night && index === 1 ? 0.9 : 1
            rim: 4
            edge: "#1b1718"
        }
    }
}

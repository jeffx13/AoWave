pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: behind
    required property PageTop page
    readonly property var view: page.view
    readonly property string tab: page.sub
    readonly property real foot: view ? view.originY + view.contentHeight : 0
    readonly property bool moves: visible && Theme.alive && !Theme.reduceMotion
    parent: view?.contentItem ?? null
    z: -1
    x: -(view?.x ?? 0)
    y: page.lower
    width: page.width
    height: Math.max(0, foot - y)
    readonly property string form: view?.form ?? ""

    Loader {
        x: Ui.sp(120)
        y: Ui.sp(40)
        active: behind.tab === "episodes" && behind.form !== "shot"
        sourceComponent: Tinted { width: Ui.sp(1260); height: Ui.sp(521); source: "qrc:/App/resources/themes/ink/dragons-mist.webp"; ink: Theme.pal.text; opacity: 0.13 }
    }
    Loader {
        x: -Ui.sp(20)
        y: behind.height - height + Ui.sp(190)
        active: behind.tab === "trackers"
        sourceComponent: Tinted { width: Ui.sp(1420); height: Ui.sp(648); source: "qrc:/App/resources/themes/ink/bamboo-mist.webp"; ink: Theme.pal.text; opacity: 0.20 }
    }
    Loader {
        x: behind.width - width - Ui.sp(48)
        y: behind.height - height + Ui.sp(190)
        active: behind.tab === "download"
        sourceComponent: Tinted { width: Ui.sp(330); height: Ui.sp(269); source: "qrc:/App/resources/themes/ink/puppies-mist.webp"; ink: Theme.pal.text; opacity: 0.85 }
    }
    Loader {
        anchors.fill: parent
        active: behind.tab === "comments"
        sourceComponent: Item {
            id: aside
            // the room beside the comments
            readonly property real free: width - Ui.sp(980)
            visible: free > Ui.sp(120)
            InkSpray { x: parent.width - width; y: Math.max(Ui.sp(200), Math.min(parent.height, behind.view.contentY - behind.y + behind.view.height) - height - Ui.sp(10)); width: Math.min(Ui.sp(370), aside.free); height: width * 0.657; moves: behind.moves }
            InkSpray { x: parent.width - width; y: -Ui.sp(8); width: Math.min(Ui.sp(220), aside.free); height: width * 0.655; late: true; moves: behind.moves; opacity: Theme.night ? 0.34 : 0.55 }
        }
    }
}

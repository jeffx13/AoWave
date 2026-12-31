import QtQuick
import App

Skin {
    id: look
    required property Item control
    inset: Ui.sp(34)
    ScrapPic { anchors.fill: parent; name: "black"; dark: true; lap: Qt.size(Ui.sp(560), Ui.sp(560)) }
    Rectangle {
        width: Ui.sp(18)
        height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#77000000" }
            GradientStop { position: 1; color: "#00000000" }
        }
    }
    Rectangle {
        x: -width
        width: Ui.sp(10)
        height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#00000000" }
            GradientStop { position: 1; color: "#80000000" }
        }
    }
    Rectangle {
        readonly property Item print_: {
            const find = (at, deep) => {
                for (const one of at?.children ?? []) {
                    const hit = one as CoverImage ? one : deep > 0 ? find(one, deep - 1) : null
                    if (hit) return hit
                }
                return null
            }
            return find(look.control, 3)
        }
        // the void reads ask again as anything between the two moves
        readonly property point at: {
            void look.width
            for (let one = print_; one && one !== look.control; one = one.parent) { void one.x; void one.y }
            return print_ ? print_.mapToItem(look, 0, 0) : Qt.point(0, 0)
        }
        visible: print_?.visible ?? false
        x: at.x - Ui.sp(3)
        y: at.y - Ui.sp(3)
        width: (print_?.width ?? 0) + Ui.sp(6)
        height: (print_?.height ?? 0) + Ui.sp(6)
        color: "#e6dccb"
    }
    Repeater {
        model: Math.max(0, Math.ceil(look.height / Ui.sp(30)))
        Rectangle {
            required property int index
            x: Ui.sp(13)
            y: index * Ui.sp(30) + Ui.sp(9)
            width: Ui.sp(7)
            height: width
            radius: width / 2
            color: "#000000"
            border { width: 1; color: "#33ffffff" }
        }
    }
}

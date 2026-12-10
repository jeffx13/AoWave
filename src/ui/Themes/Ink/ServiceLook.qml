import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property int at: control.index
    readonly property bool onBoard: control.cell !== undefined
    Rectangle { visible: look.onBoard; y: parent.height - 1; width: parent.width; height: 1; color: look.pal.line }
    Tinted {
        visible: {
            void look.control.y
            void look.control.parent?.height
            return !look.onBoard && [...(look.control.parent?.children ?? [])].some(other => other.visible && other !== look.control
                                                                                             && other.y > look.control.y && other["name"] !== undefined)
        }
        x: Ui.sp([44, 66, 30, 52][look.at % 4])
        y: parent.height + Ui.sp(3)
        width: Ui.sp([210, 170, 250, 190][look.at % 4])
        height: Ui.sp(6)
        source: "qrc:/App/resources/themes/ink/dash.webp"
        ink: look.pal.text
        opacity: 0.45
    }
}

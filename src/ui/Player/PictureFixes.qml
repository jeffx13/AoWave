import QtQuick
import QtQuick.Layouts

GridLayout {
    Layout.fillWidth: true
    Layout.topMargin: Ui.sp(4)
    Layout.bottomMargin: Ui.sp(4)
    columnSpacing: Ui.sp(6)
    rowSpacing: Ui.sp(8)
    columns: {
        const widest = Math.max(0, ...Array.from(children, child => (child as PictureFix)?.needs ?? 0))
        return [4, 2, 1].find(n => n === 1 || (n <= children.length && widest * n + columnSpacing * (n - 1) <= width))
    }
}

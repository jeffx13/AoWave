import QtQuick
import App

// the name of today's special issue, or "" on an ordinary day
QtObject {
    readonly property string feast: ["newyear", "spring", "lanterns", "midautumn", "halloween", "solstice", "christmas"].includes(World.feast) ? World.feast : ""
    readonly property string name: ({ newyear: qsTr("New Year special"), spring: qsTr("Spring Festival special"), lanterns: qsTr("Lantern Festival special"),
                                      midautumn: qsTr("Mid-Autumn special"), halloween: qsTr("Halloween special"), solstice: qsTr("Winter solstice special"),
                                      christmas: qsTr("Christmas special") })[feast] ?? ""
}

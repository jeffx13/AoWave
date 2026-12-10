pragma ComponentBehavior: Bound
import QtQuick
import App

Loader {
    id: sheet
    property int page: 0
    property Component weekPage
    // scope is the open book, which holds what the special is printed from
    required property var scope
    width: 600
    height: 850
    sourceComponent: scope.special ? special : weekPage
    Component { id: special; MangaSpecial { leaf: sheet.page; scope: sheet.scope } }
}

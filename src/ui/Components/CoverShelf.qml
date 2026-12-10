pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import App

// the last covers stay decoded, since Qt keeps only three of those nobody shows
Item {
    id: shelf
    visible: false

    readonly property var covers: new Map()
    // poster shape by site, type and order, for the placeholders of the next list
    readonly property var shapes: ({})
    // with the options of CoverImage's own, or each cover would be read twice
    readonly property Component keeper: Component { Picture { asynchronous: true } }

    function keep(source, width) {
        const key = width + " " + source
        let kept = covers.get(key)
        if (!kept) {
            const oldest = covers.size < 160 ? undefined : covers.keys().next().value
            kept = oldest === undefined ? keeper.createObject(shelf) : covers.get(oldest)
            covers.delete(oldest)
            kept.source = ""
            kept.sourceSize.width = width
            kept.source = source
        }
        covers.delete(key)
        covers.set(key, kept)
    }
}

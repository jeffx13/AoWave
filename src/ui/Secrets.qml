pragma Singleton
import QtQuick
import App

QtObject {
    readonly property var all: Array.from(Theme.all).reduce((list, look) =>
        list.concat(look.secrets.map(one => Object.assign({ theme: look.name, label: look.label }, one))), [])
    // by id, the second it was found at
    property var found: JSON.parse(App.settings.value("ui/secrets", "{}"))
    readonly property int count: all.filter(one => found[one.id]).length

    property string playing: ""
    property string untold: ""
    onPlayingChanged: if (playing === "" && untold !== "") {
        tell(untold)
        untold = ""
    }
    function call(id) {
        playing = id
        find(id)
    }

    function find(id) {
        if (found[id]) return
        if (!all.some(each => each.id === id)) return
        found = Object.assign({}, found, { [id]: Math.floor(Date.now() / 1000) })
        App.settings.setValue("ui/secrets", JSON.stringify(found))
        if (playing !== "") untold = id
        else tell(id)
    }
    function tell(id) {
        const name = all.find(each => each.id === id)?.name ?? ""
        Ui.offerAction(qsTr("Secret found: %1 (%2 of %3)").arg(name).arg(count).arg(all.length), qsTr("Open"), () => Ui.openSecrets(), "secret")
    }
}

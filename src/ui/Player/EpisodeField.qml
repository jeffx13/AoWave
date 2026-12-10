import QtQuick
import App

AppTextField {
    id: field
    property string prefilled: ""
    property string prefilledShow: ""
    // names a variety show's issue too, as 第11期下
    property bool issues: false
    showClearButton: true

    function offerShowName() {
        const hints = App.playlist.subtitleHints()
        const show = hints.show || App.playlist.currentShowName()
        const pad = n => (n < 10 ? "0" : "") + n
        const episode = hints.season > 0 && hints.episode > 0 ? "S" + pad(hints.season) + "E" + pad(hints.episode)
                      : hints.episode > 0 ? "E" + pad(hints.episode) : field.issues ? hints.issue ?? "" : ""
        // a title typed for one show says nothing about the next
        const edited = text !== "" && text !== prefilled && show === prefilledShow
        prefilledShow = show
        prefilled = hints.show && episode ? show + " " + episode : show
        text = !edited ? prefilled : hints.episode > 0 ? text.replace(/\b(S\d+)?E\d+\s*$/i, episode) : text
    }
    Component.onCompleted: offerShowName()
    Connections {
        target: App.playlist
        function onCurrentItemChanged() { field.offerShowName() }
    }
}

pragma ComponentBehavior: Bound
import QtQml
import QtQuick
import App

Item {
    id: root
    required property MpvPlayer player
    readonly property var subtitles: root.player.subtitles
    // always four, so the row keeps its size; an odd speed replaces the nearest but 1×
    readonly property real speed: Math.round(root.player.speed * 100) / 100
    readonly property var speeds: {
        const usual = [1, 1.25, 1.5, 2]
        if (usual.includes(speed)) return usual
        const nearest = usual.slice(1).sort((a, b) => Math.abs(a - speed) - Math.abs(b - speed))[0]
        return usual.map(one => one === nearest ? speed : one).sort((a, b) => a - b)
    }
    signal editorReleased()
    // short names like 1080p, in full where two share one
    readonly property var qualityNames: {
        const short = qualities.list.map(row => {
            const size = /^(\d+)×(\d+)/.exec(row.name)
            return size ? Math.max(Number(size[2]), Math.round(Number(size[1]) * 9 / 16)) + "p" : row.name
        })
        return short.map((name, index) => short.indexOf(name) === short.lastIndexOf(name) ? name : qualities.list[index].name)
    }
    // as many of a name's parts as tell it from the others
    readonly property var voiceNames: {
        const names = voices.list.map(row => row.name)
        return names.map(name => {
            const parts = name.split(" · ")
            for (let i = 1; i < parts.length; ++i) {
                const start = parts.slice(0, i).join(" · ")
                if (!names.some(other => other !== name && (other + " · ").startsWith(start + " · "))) return start
            }
            return name
        })
    }

    // a model's rows in one list
    component Rows: Instantiator {
        property int changes: 0
        readonly property var list: {
            void changes
            const rows = []
            for (let i = 0; i < count; ++i)
                if (objectAt(i)) rows.push(objectAt(i))
            return rows
        }
        delegate: QtObject {
            required property string name
            required property int index
            required property var model
        }
        onObjectAdded: ++changes
        onObjectRemoved: ++changes
    }
    Rows { id: qualities; model: root.player.videoList }
    Rows { id: servers; model: App.playlist.serverList }
    Rows { id: tracks; model: root.subtitles }

    Rows { id: voices; model: root.player.audioList }

    component Flip: AppSwitch {
        id: flip
        property string tip: ""
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Accessible.name: tip
        Loader {
            active: flip.hovered && flip.tip !== ""
            sourceComponent: AppToolTip { parent: flip; text: flip.tip; visible: true }
        }
    }
    component SubtitleRow: SettingRow {
        id: line
        required property int slot
        required property var subtitle
        enabled: tracks.list.length > 0
        PanelChoice {
            parts: [{ key: "0", label: qsTr("Off") }].concat(tracks.list.map(row => ({ key: String(row.model.trackId), label: row.name })))
            current: String(root.subtitles.visible ? line.subtitle.trackId : 0)
            onPicked: key => {
                if (key !== "0" && Number(key) === line.subtitle.trackId) root.subtitles.toggle()
                else if (key !== "0") root.subtitles.pick(Number(key), line.slot)
                else if (line.slot === 1) root.subtitles.clear()
                else root.subtitles.pick(line.subtitle.trackId, line.slot)
            }
        }
    }
    component DelayRow: SettingRow {
        id: delayRow
        required property var subtitle
        enabled: subtitle.trackId !== 0
        label: qsTr("Delay")
        DelayBox {
            seconds: delayRow.subtitle.delay
            tip: qsTr("Delay: plus shows it later")
            onMoved: seconds => delayRow.subtitle.delay = seconds
            onUnfocused: root.editorReleased()
        }
    }

    PanelCards {
        PanelCard {
            title: qsTr("Video")
            icon: "video"
            SettingRow {
                visible: !App.playlist.failedHasServers
                label: qsTr("Quality")
                PanelChoice {
                    parts: qualities.list.map((row, index) => ({ key: String(row.index), label: root.qualityNames[index] }))
                    current: String(root.player.videoList.currentIndex)
                    onPicked: key => {
                        const row = qualities.list[Number(key)]
                        Ui.pickQuality(root.player, row.index, row.model.locked ? row.name : "")
                    }
                }
            }
            SettingRow {
                label: qsTr("Server")
                PanelChoice {
                    parts: servers.list.map(row => ({ key: String(row.index), label: row.name }))
                    current: String(App.playlist.serverList.currentIndex)
                    onPicked: key => App.playlist.pickServer(Number(key))
                }
            }
            SettingRow {
                label: qsTr("Audio")
                PanelChoice {
                    parts: voices.list.map((row, index) => ({ key: String(row.index), label: root.voiceNames[index] }))
                    current: String(root.player.audioList.currentIndex)
                    onPicked: key => root.player.setAudioIndex(Number(key))
                }
            }
            SettingRow {
                label: qsTr("Speed")
                PanelChoice {
                    parts: root.speeds.map(speed => ({ key: String(speed), label: speed + "×" }))
                    current: String(root.speed)
                    onPicked: key => root.player.speed = Number(key)
                }
            }
        }
        PanelCard {
            column: 1
            title: qsTr("Subtitles")
            icon: "captions"
            note: tracks.list.length > 0 ? "" : qsTr("None")
            tools: Flip {
                tip: qsTr("Show subtitles")
                enabled: root.subtitles.count > 0
                checked: root.subtitles.first.trackId !== 0 && root.subtitles.visible
                onToggled: root.subtitles.toggle()
            }
            SubtitleRow { id: firstRow; label: qsTr("First"); nameRoom: secondRow.ownRoom; slot: 1; subtitle: root.subtitles.first }
            DelayRow { subtitle: root.subtitles.first }
            SubtitleRow { id: secondRow; label: qsTr("Second"); nameRoom: firstRow.ownRoom; slot: 2; subtitle: root.subtitles.second }
        }
        PanelCard {
            column: 1
            title: qsTr("Danmaku")
            icon: "danmaku"
            note: !root.player.hasDanmaku ? qsTr("None") : "%L1 / %L2\u009C%L1".arg(root.player.danmakuDrawn).arg(root.player.danmakuTotal)
            tools: Flip {
                tip: qsTr("Show danmaku") + "\n" + qsTr("For this show")
                enabled: root.player.hasDanmaku
                checked: enabled && root.player.danmakuShown
                onToggled: root.player.danmakuShown = checked
            }
            PanelSlider {
                enabled: root.player.hasDanmaku && root.player.danmakuShown
                label: qsTr("At once")
                from: 1; to: App.settings.danmakuRoom; stepSize: 1
                endText: qsTr("All that fit")
                commitOnRelease: true
                value: App.settings.danmakuAtOnce > 0 ? Math.min(App.settings.danmakuAtOnce, to) : to
                onMoved: v => App.settings.danmakuAtOnce = v >= to ? 0 : v
            }
        }
        PanelCard {
            title: qsTr("Picture")
            icon: "image"
            SettingRow {
                label: qsTr("Upscaler")
                PanelChoice {
                    parts: root.player.upscalers.map(option => ({ key: option.id, label: option.name }))
                    current: App.settings.picture.upscaler
                    onPicked: key => root.player.pickUpscaler(key)
                }
            }
            PictureFixes {
                PictureFix {
                    text: qsTr("Too dark")
                    iconName: "brightness"
                    tip: qsTr("Dark scenes get lighter and black stays black. For every show.")
                    on: App.settings.picture.tooDark
                    onClicked: App.settings.picture = { tooDark: !on }
                }
                PictureFix {
                    text: qsTr("Washed out")
                    iconName: "contrast"
                    tip: qsTr("For a washed-out picture, with grey where black should be. For this show.")
                    on: root.player.frame.greyBlacks
                    onClicked: root.player.setFrame({ greyBlacks: !on })
                }
            }
        }
        PanelCard {
            column: 1
            title: qsTr("After the episode")
            icon: "skip-forward"
            SettingRow {
                label: qsTr("Then")
                PanelChoice {
                    parts: [{ key: "0", label: qsTr("Next") }, { key: "1", label: qsTr("Wait") }, { key: "2", label: qsTr("Stop") }]
                    current: String(App.settings.afterEpisode)
                    onPicked: key => App.settings.afterEpisode = Number(key)
                }
            }
        }
    }
}

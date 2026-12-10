pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: summary

    required property var account
    // a Sign out waits behind Undo, and the card shows it signed out meanwhile
    property bool leaving: false
    signal signOutAsked()
    readonly property bool signedIn: account.signedIn && !leaving
    readonly property color tone: account.tone === "ok" ? Theme.textSuccess
                                : account.tone === "warn" ? Theme.textWarning
                                : account.tone === "bad" ? Theme.textDanger : Theme.textMuted
    readonly property string who: signedIn ? (account.name !== "" ? account.name : qsTr("Signed in")) : qsTr("Not signed in")
    readonly property var details: signedIn ? [{ label: qsTr("Session"), value: account.expiry },
                                               { label: qsTr("Last checked"), value: account.checked }].concat(account.details) : []
    readonly property real detailLabelWidth: {
        void detailMetrics.font
        return Math.ceil(details.reduce((most, detail) => Math.max(most, detailMetrics.advanceWidth(detail.label)), 0))
    }
    FontMetrics { id: detailMetrics; font.pixelSize: Ui.tp(Theme.metadataSize) }

    Layout.fillWidth: true
    spacing: 10

    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        Avatar {
            Layout.alignment: summary.signedIn ? Qt.AlignVCenter : Qt.AlignTop
            name: summary.signedIn && summary.account.name !== "" ? summary.account.name : summary.account.label
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            Text {
                Layout.fillWidth: true
                text: summary.who
                color: Theme.textPrimary
                font { pixelSize: Ui.tp(Theme.bodySize) }
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: !summary.signedIn
                text: summary.account.offlineHint
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.metadataSize)
                wrapMode: Text.Wrap
            }
        }

        AppButton {
            Layout.alignment: Qt.AlignTop
            text: summary.signedIn ? qsTr("Sign out") : qsTr("Sign in")
            secondary: summary.signedIn
            enabled: !summary.leaving && (summary.signedIn || summary.account.canSignIn !== false)
            onClicked: summary.signedIn ? summary.signOutAsked() : summary.account.signIn()
        }
    }

    Text {
        Layout.fillWidth: true
        visible: summary.signedIn && text !== ""
        text: summary.account.membership
        color: summary.tone
        font.pixelSize: Ui.tp(Theme.bodySize)
        wrapMode: Text.Wrap
    }

    RowLayout {
        id: trouble
        readonly property bool broken: summary.account.problem !== ""
        Layout.fillWidth: true
        visible: summary.signedIn && (broken || summary.account.caution !== "")
        spacing: Ui.sp(12)
        AppIcon { name: "circle-alert"; size: Ui.sp(18); color: trouble.broken ? Theme.textDanger : Theme.textWarning }
        Text {
            Layout.fillWidth: true
            text: trouble.broken ? summary.account.problem : summary.account.caution
            color: trouble.broken ? Theme.textDanger : Theme.textWarning
            font.pixelSize: Ui.tp(Theme.metadataSize)
            wrapMode: Text.Wrap
        }
        AppButton {
            visible: !trouble.broken || !summary.account.unreachable
            text: qsTr("Sign in again")
            secondary: !trouble.broken
            onClicked: summary.account.signIn()
        }
    }

    Skinned { id: line; visible: summary.signedIn; Layout.fillWidth: true; Layout.preferredHeight: Ui.sp(9); part: "RailRule"; control: line }

    Repeater {
        model: summary.details
        delegate: RowLayout {
            id: detail
            required property var modelData
            Layout.fillWidth: true
            visible: modelData.value !== ""
            spacing: 14
            Text {
                Layout.preferredWidth: Math.max(Ui.sp(120), summary.detailLabelWidth)
                Layout.alignment: Qt.AlignTop
                text: detail.modelData.label
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.metadataSize)
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                text: detail.modelData.value
                color: Theme.textSecondary
                font.pixelSize: Ui.tp(Theme.metadataSize)
                wrapMode: Text.Wrap
            }
        }
    }

    AppButton {
        visible: summary.signedIn
        text: summary.account.busy ? qsTr("Checking…") : qsTr("Check now")
        secondary: true
        enabled: !summary.account.busy
        onClicked: summary.account.refresh()
    }
}

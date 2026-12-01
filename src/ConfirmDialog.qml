import QtQuick
import QtQuick.Controls

// The only dialog in prom that asks before something cannot be undone:
// deleting from the trash or emptying it.
Popup {
    id: dialog

    property string title: ""
    property string message: ""
    property string actionText: ""
    property string action: ""
    signal confirmed()

    modal: true
    focus: true
    closePolicy: Popup.NoAutoClose
    dim: true
    Overlay.modal: Rectangle { color: "#73000000" }
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(460, (parent ? parent.width : 460) - 64)
    topPadding: 1
    leftPadding: 1
    rightPadding: 1
    bottomPadding: 1

    function ask(titleText, messageText, actionLabel, actionId) {
        title = titleText
        message = messageText
        actionText = actionLabel
        action = actionId
        open()
    }

    onOpened: contentItem.forceActiveFocus()

    background: OreFrame {
        fill: theme.darkBackground
        line: Qt.rgba(0, 0, 0, .80)
    }

    contentItem: Column {
        id: column

        width: dialog.width - 2
        spacing: 0
        focus: true
        Keys.onEscapePressed: dialog.close()
        Keys.onReturnPressed: dialog.confirmed()
        Keys.onEnterPressed: dialog.confirmed()

        // ---- title band ----------------------------------------------------
        Rectangle {
            width: parent.width
            height: 42
            color: theme.selection

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 4
                color: theme.danger
            }

            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 0
                text: dialog.title
                color: theme.brightForeground
                font.pixelSize: 13
                font.letterSpacing: 1.5
                font.capitalization: Font.AllUppercase
                font.weight: Font.Bold
            }

        }

        // ---- body ----------------------------------------------------------
        Item {
            width: parent.width
            implicitHeight: body.implicitHeight + 36

            Column {
                id: body
                x: 18
                y: 18
                width: parent.width - 36
                spacing: 10

                Text {
                    width: parent.width
                    text: dialog.message
                    color: theme.foreground
                    font.pixelSize: 13
                    lineHeight: 1.25
                    wrapMode: Text.Wrap
                }

                Text {
                    width: parent.width
                    text: qsTr("This cannot be undone.")
                    color: theme.muted
                    font.pixelSize: 10
                }
            }
        }

        // ---- footer --------------------------------------------------------
        Rectangle {
            width: parent.width
            implicitHeight: footer.implicitHeight + 24
            color: theme.selection


            Column {
                id: footer
                x: 16
                y: 12
                width: parent.width - 32
                spacing: 8

                ActionButton {
                    width: parent.width
                    text: dialog.actionText
                    danger: true
                    onClicked: dialog.confirmed()
                }

                ActionButton {
                    width: parent.width
                    text: qsTr("Cancel")
                    onClicked: dialog.close()
                }
            }
        }
    }
}

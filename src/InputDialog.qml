import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// A small modal used for the one thing prom asks the user to type: a new name.
// Ore UI shape: a title band, a flat body and a footer of full-width buttons.
Popup {
    id: dialog

    property string title: ""
    property string placeholder: ""
    property string actionText: ""
    property bool renameMode: false
    property bool fileMode: false
    property bool positiveAction: false
    property string error: ""
    signal submitted(string value)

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

    function present(titleText, placeholderText, action, initial, rename, file, positive) {
        title = titleText
        placeholder = placeholderText
        actionText = action
        renameMode = rename === true
        fileMode = file === true
        positiveAction = positive === true
        error = ""
        field.text = initial
        open()
    }

    function applySuffix(extension) {
        const text = field.text.trim()
        const dot = text.lastIndexOf(".")
        let base = dot > text.lastIndexOf("/") ? text.slice(0, dot) : text
        if (base.length === 0)
            base = qsTr("New file")
        field.text = base + extension
        field.forceActiveFocus()
        field.select(0, base.length)
    }

    function submit() {
        error = ""
        submitted(field.text)
    }

    background: OreFrame {
        fill: theme.darkBackground
        line: Qt.rgba(0, 0, 0, .80)
    }

    contentItem: Column {
        width: dialog.width - 2
        spacing: 0

        // ---- title band ----------------------------------------------------
        Rectangle {
            width: parent.width
            height: 42
            color: theme.selection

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

            Item {
                anchors.right: parent.right
                anchors.rightMargin: 9
                anchors.verticalCenter: parent.verticalCenter
                width: 24
                height: 24

                OrePlate {
                    fill: closeMouse.containsMouse ? theme.lighterBackground : theme.darkBackground
                    pressed: closeMouse.pressed
                }

                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 0
                    text: "×"
                    color: theme.foreground
                    font.pixelSize: 16
                }

                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dialog.close()
                }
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
                spacing: 12

                Column {
                    width: parent.width
                    spacing: 6

                    Text {
                        text: dialog.placeholder
                        color: theme.muted
                        font.pixelSize: 9
                        font.letterSpacing: .8
                        font.capitalization: Font.AllUppercase
                    }

                    TextField {
                        id: field
                        width: parent.width
                        height: 38
                        placeholderText: ""
                        color: theme.brightForeground
                        placeholderTextColor: theme.muted
                        selectionColor: theme.accent
                        selectedTextColor: theme.accentForeground
                        font.pixelSize: 13
                        leftPadding: 10
                        rightPadding: 10
                        verticalAlignment: TextInput.AlignVCenter
                        selectByMouse: true
                        background: OreFrame {
                            fill: theme.darkerBackground
                            line: field.activeFocus ? theme.accent : Qt.rgba(0, 0, 0, .70)
                            sunken: true
                        }
                        onAccepted: dialog.submit()
                        Keys.onEscapePressed: dialog.close()
                    }
                }

                Column {
                    width: parent.width
                    spacing: 6
                    visible: dialog.fileMode

                    Text {
                        text: qsTr("Extension")
                        color: theme.muted
                        font.pixelSize: 9
                        font.letterSpacing: .8
                        font.capitalization: Font.AllUppercase
                    }

                    Flow {
                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: [".txt", ".md", ".json", ".css", ".html", ".js", ".py", ".sh", ".csv"]

                            delegate: Rectangle {
                                id: chip
                                required property string modelData

                                width: chipText.implicitWidth + 14
                                height: 22
                                color: chipArea.containsMouse ? theme.selection : theme.darkerBackground
                                border.width: 1
                                border.color: chipArea.containsMouse ? theme.accent : Qt.rgba(0, 0, 0, .65)


                                Text {
                                    id: chipText
                                    anchors.centerIn: parent
                                    text: chip.modelData
                                    color: chipArea.containsMouse ? theme.brightForeground : theme.foreground
                                    font.pixelSize: 9
                                }

                                MouseArea {
                                    id: chipArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: dialog.applySuffix(chip.modelData)
                                }
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    visible: dialog.error.length > 0
                    text: "! " + dialog.error
                    color: theme.danger
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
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
                    primary: !dialog.positiveAction
                    positive: dialog.positiveAction
                    onClicked: dialog.submit()
                }

                ActionButton {
                    width: parent.width
                    text: qsTr("Cancel")
                    onClicked: dialog.close()
                }
            }
        }
    }

    onOpened: {
        field.forceActiveFocus()
        // For a new file keep the extension out of the selection so typing a
        // name does not erase it.
        const dot = field.text.lastIndexOf(".")
        if (dialog.fileMode && dot > 0)
            field.select(0, dot)
        else
            field.selectAll()
    }
}

import QtQuick
import QtQuick.Controls

// Every shortcut in one place, opened with ?. Three columns keep it short
// enough to read without scrolling, and each key combo sits in a pixel keycap.
Popup {
    id: overlay

    property var navigate: [
        { keys: "↑  ↓", label: qsTr("Move") },
        { keys: "Home  End", label: qsTr("First / last") },
        { keys: "Page Up  Page Down", label: qsTr("Move") },
        { keys: "Enter", label: qsTr("Open") },
        { keys: "←  Backspace", label: qsTr("Up one folder") },
        { keys: "Alt + ←", label: qsTr("Back") },
        { keys: "Alt + →", label: qsTr("Forward") },
        { keys: "Ctrl + L", label: qsTr("Go to path") }
    ]
    property var fileActions: [
        { keys: "Ctrl + F", label: qsTr("Filter") },
        { keys: "F2", label: qsTr("Rename") },
        { keys: "Ctrl + Shift + N", label: qsTr("New folder") },
        { keys: "Ctrl + Shift + F", label: qsTr("New file") },
        { keys: "Ctrl + Shift + O", label: qsTr("Open with") },
        { keys: "Ctrl + C", label: qsTr("Copy") },
        { keys: "Ctrl + X", label: qsTr("Cut") },
        { keys: "Ctrl + V", label: qsTr("Paste") },
        { keys: "Delete", label: qsTr("Move to Trash") },
        { keys: "Shift + Delete", label: qsTr("Delete forever") },
        { keys: "Ctrl + A", label: qsTr("Select all") },
        { keys: "Alt + Enter", label: qsTr("Properties") }
    ]
    property var viewActions: [
        { keys: "Ctrl + 1", label: qsTr("List view") },
        { keys: "Ctrl + 2", label: qsTr("Tile view") },
        { keys: "Esc", label: qsTr("Deselect") },
        { keys: "Ctrl + H", label: qsTr("Hidden files") },
        { keys: "Ctrl + I", label: qsTr("Details panel") },
        { keys: "Ctrl + R  F5", label: qsTr("Refresh") },
        { keys: "?", label: qsTr("This list") },
        { keys: "Q", label: qsTr("Quit") }
    ]
    property var mouseActions: [
        { keys: qsTr("Double-click"), label: qsTr("Open") },
        { keys: qsTr("Ctrl / Shift"), label: qsTr("Multi-select") },
        { keys: qsTr("Drag empty space"), label: qsTr("Select") },
        { keys: qsTr("Right-click"), label: qsTr("Menu") },
        { keys: qsTr("Right-click a place"), label: qsTr("Sidebar menu") },
        { keys: qsTr("Drag"), label: qsTr("Move") },
        { keys: "Ctrl + " + qsTr("Drag"), label: qsTr("Copy") },
        { keys: qsTr("Mouse Back / Forward"), label: qsTr("Back") + " / " + qsTr("Forward") }
    ]

    parent: Overlay.overlay
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    modal: true
    focus: true
    dim: false
    padding: 0
    closePolicy: Popup.CloseOnEscape

    background: Rectangle { color: "#00000099" }

    contentItem: Item {
        focus: true
        Keys.onEscapePressed: overlay.close()

        MouseArea {
            anchors.fill: parent
            onClicked: overlay.close()
        }

        OreFrame {
            id: panel
            anchors.centerIn: parent
            width: Math.min(920, parent.width - 64)
            height: Math.min(640, parent.height - 48)
            fill: theme.darkBackground
            line: Qt.rgba(0, 0, 0, .80)

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            // ---- title band ------------------------------------------------
            Rectangle {
                id: header
                width: parent.width
                height: 46
                color: theme.selection

                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 0
                    text: qsTr("Keyboard shortcuts")
                    color: theme.blue
                    font.pixelSize: 14
                    font.letterSpacing: 2
                    font.capitalization: Font.AllUppercase
                    font.weight: Font.Bold
                }

                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Rectangle {
                        width: 34
                        height: 22
                        color: theme.darkerBackground
                        border.width: 1
                        border.color: Qt.rgba(0, 0, 0, .65)


                        Text {
                            anchors.centerIn: parent
                            text: "Esc"
                            color: theme.foreground
                            font.pixelSize: 9
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Close")
                        color: theme.muted
                        font.pixelSize: 10
                    }
                }

            }

            // ---- body ------------------------------------------------------
            Item {
                anchors.fill: parent
                anchors.topMargin: 66
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                anchors.bottomMargin: 18

                Row {
                    id: columns

                    readonly property real columnWidth: (width - (third.visible ? 48 : 24))
                                                        / (third.visible ? 3 : 2)

                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 24

                    Column {
                        width: columns.columnWidth
                        spacing: 16

                        Section {
                            heading: qsTr("Navigate")
                            rows: overlay.navigate
                        }

                        Section {
                            heading: qsTr("Files")
                            rows: overlay.fileActions
                        }
                    }

                    Column {
                        width: columns.columnWidth
                        spacing: 16

                        Section {
                            heading: qsTr("View")
                            rows: overlay.viewActions
                        }

                        Section {
                            heading: qsTr("Mouse")
                            rows: overlay.mouseActions
                        }
                    }

                    Column {
                        id: third
                        visible: panel.width >= 860
                        width: columns.columnWidth
                        spacing: 16

                        Row {
                            spacing: 10

                            FileGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                kind: "logo"
                                size: 30
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0

                                Text {
                                    text: "PROM"
                                    color: theme.brightForeground
                                    font.pixelSize: 14
                                    font.letterSpacing: 3
                                    font.weight: Font.Bold
                                }

                                Text {
                                    text: qsTr("file manager")
                                    color: theme.muted
                                    font.pixelSize: 8
                                    font.letterSpacing: .5
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: qsTr("Every action is also in the right-click menu.")
                            color: theme.muted
                            font.pixelSize: 10
                            wrapMode: Text.Wrap
                        }

                        Text {
                            width: parent.width
                            text: qsTr("Cut or copied files wait on the clipboard until you paste them or quit.")
                            color: theme.muted
                            font.pixelSize: 10
                            wrapMode: Text.Wrap
                        }

                        Text {
                            width: parent.width
                            text: qsTr("Deleted files go to the system trash; there, Delete removes them for good.")
                            color: theme.muted
                            font.pixelSize: 10
                            wrapMode: Text.Wrap
                        }

                        Text {
                            width: parent.width
                            text: qsTr("Use the + row to pin the current folder; right-click a place to remove it.")
                            color: theme.muted
                            font.pixelSize: 10
                            wrapMode: Text.Wrap
                        }
                    }
                }


                Text {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    text: "PROM " + Qt.application.version
                    color: theme.muted
                    font.pixelSize: 8
                    font.letterSpacing: 1
                }

                Text {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    text: "↑ ↓  " + qsTr("Move") + "   Enter  " + qsTr("Open") + "   ?  " + qsTr("Close")
                    color: theme.muted
                    font.pixelSize: 8
                }
            }
        }
    }

    component Section: Column {
        id: section

        property string heading: ""
        property var rows: []

        width: parent ? parent.width : 0
        spacing: 7

        Text {
            text: "▪ " + section.heading
            color: theme.muted
            font.pixelSize: 9
            font.letterSpacing: 1.2
            font.capitalization: Font.AllUppercase
        }

        Column {
            width: parent.width
            spacing: 2

            Repeater {
                model: section.rows

                delegate: Item {
                    width: parent ? parent.width : 0
                    height: 20

                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 126
                        height: 18
                        color: theme.darkerBackground
                        border.width: 1
                        border.color: Qt.rgba(0, 0, 0, .65)


                        Text {
                            anchors.centerIn: parent
                            text: modelData.keys
                            color: theme.brightForeground
                            font.pixelSize: 9
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.rightMargin: 138
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.label
                        color: theme.foreground
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}

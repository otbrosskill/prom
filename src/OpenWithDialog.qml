import QtQuick
import QtQuick.Controls

// Picks which installed application opens the selected file. The list comes
// from desktop entries that declare the file's MIME type, with the default
// application on top.
Popup {
    id: dialog

    property string fileName: ""
    property string filePath: ""
    property var apps: []
    property int current: -1
    property bool always: false
    signal chosen(string desktopFile, bool always)

    modal: true
    focus: true
    closePolicy: Popup.NoAutoClose
    dim: true
    Overlay.modal: Rectangle { color: "#73000000" }
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(520, (parent ? parent.width : 520) - 64)
    topPadding: 1
    leftPadding: 1
    rightPadding: 1
    bottomPadding: 1

    function present(name, path) {
        fileName = name
        filePath = path
        apps = backend.openWithApps(path)
        current = apps.length > 0 ? 0 : -1
        always = false
        open()
    }

    function choose(index) {
        if (index < 0 || index >= apps.length)
            return
        const desktopFile = apps[index].desktopFile
        const remember = always
        close()
        chosen(desktopFile, remember)
    }

    function moveCurrent(step) {
        if (apps.length === 0)
            return
        current = Math.max(0, Math.min(apps.length - 1, current + step))
    }

    onOpened: list.forceActiveFocus()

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
                text: qsTr("Open with")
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
                spacing: 10

                Text {
                    width: parent.width
                    text: dialog.fileName
                    color: theme.muted
                    font.pixelSize: 11
                    elide: Text.ElideMiddle
                }

                OreFrame {
                    width: parent.width
                    height: Math.min(300, Math.max(52, list.contentHeight + 8))
                    fill: theme.darkerBackground
                    line: Qt.rgba(0, 0, 0, .70)
                    sunken: true

                    ListView {
                        id: list
                        anchors.fill: parent
                        anchors.margins: 2
                        clip: true
                        model: dialog.apps
                        currentIndex: dialog.current
                        boundsBehavior: Flickable.StopAtBounds
                        focus: true

                        onCurrentIndexChanged: {
                            if (currentIndex >= 0 && count > 0)
                                positionViewAtIndex(currentIndex, ListView.Contain)
                        }

                        Keys.onUpPressed: {
                            dialog.moveCurrent(-1)
                            event.accepted = true
                        }
                        Keys.onDownPressed: {
                            dialog.moveCurrent(1)
                            event.accepted = true
                        }
                        Keys.onReturnPressed: {
                            dialog.choose(dialog.current)
                            event.accepted = true
                        }
                        Keys.onEnterPressed: {
                            dialog.choose(dialog.current)
                            event.accepted = true
                        }
                        Keys.onEscapePressed: {
                            dialog.close()
                            event.accepted = true
                        }

                        delegate: Rectangle {
                            required property var modelData
                            required property int index

                            width: ListView.view.width
                            height: 28
                            color: index === dialog.current
                                ? theme.accent
                                : rowMouse.containsMouse ? theme.selection
                                : "transparent"

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.right: defaultText.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.name
                                color: index === dialog.current ? theme.accentForeground : theme.foreground
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }

                            Text {
                                id: defaultText
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.isDefault ? qsTr("Default") : ""
                                color: index === dialog.current ? theme.accentForeground : theme.muted
                                opacity: index === dialog.current ? .75 : 1
                                font.pixelSize: 8
                                font.capitalization: Font.AllUppercase
                            }


                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: dialog.current = index
                                onClicked: dialog.choose(index)
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        width: parent.width - 20
                        visible: dialog.apps.length === 0
                        text: qsTr("No application can open this file type")
                        color: theme.muted
                        font.pixelSize: 11
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }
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

                Item {
                    width: parent.width
                    height: 22

                    Rectangle {
                        id: checkBox
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 14
                        height: 14
                        color: dialog.always ? theme.accent : "transparent"
                        border.width: 1
                        border.color: dialog.always ? theme.accent : theme.muted

                        Text {
                            anchors.centerIn: parent
                            visible: dialog.always
                            text: "✓"
                            color: theme.accentForeground
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }

                    Text {
                        anchors.left: checkBox.right
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Always open with this application")
                        color: theme.foreground
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: dialog.always = !dialog.always
                    }
                }

                ActionButton {
                    width: parent.width
                    text: qsTr("Open")
                    primary: true
                    enabled: dialog.current >= 0
                    onClicked: dialog.choose(dialog.current)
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

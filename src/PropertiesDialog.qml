import QtQuick
import QtQuick.Controls

// The properties sheet: the same facts Windows Explorer shows, in prom's
// block style. Folder sizes are counted in the background and fill in live.
Popup {
    id: dialog

    property string filePath: ""
    property var info: ({})

    readonly property var rows: [
        { label: qsTr("Type"), value: dialog.info.type || "" },
        { label: qsTr("Location"), value: dialog.info.location || "" },
        { label: qsTr("Size"), value: dialog.info.sizeText || "" },
        { label: qsTr("Contents"),
          value: dialog.info.isDir && !dialog.info.pending
                 ? qsTr("%1 files · %2 folders")
                       .arg(dialog.info.files || 0).arg(dialog.info.folders || 0)
                 : "",
          hidden: !dialog.info.isDir },
        { label: qsTr("Modified"), value: dialog.info.modified || "" },
        { label: qsTr("Permissions"), value: dialog.info.permissions || "" },
        { label: qsTr("Owner"),
          value: (dialog.info.owner || "")
                 + (dialog.info.group ? " · " + dialog.info.group : "") },
        { label: qsTr("Target"), value: dialog.info.target || "",
          hidden: dialog.info.isLink !== true }
    ]

    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    dim: true
    Overlay.modal: Rectangle { color: "#73000000" }
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(540, (parent ? parent.width : 540) - 64)
    height: 430
    topPadding: 1
    leftPadding: 1
    rightPadding: 1
    bottomPadding: 1

    function present(path) {
        filePath = path
        info = ({})
        open()
        backend.loadProperties(path)
    }

    onOpened: contentItem.forceActiveFocus()
    onClosed: filePath = ""

    background: OreFrame {
        fill: theme.darkBackground
        line: Qt.rgba(0, 0, 0, .80)
    }

    contentItem: Item {
        id: column

        implicitWidth: dialog.width - 2
        implicitHeight: dialog.height - 2
        focus: true
        Keys.onEscapePressed: dialog.close()

        Rectangle {
            id: header
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 42
            color: theme.selection

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 4
                color: theme.accent
            }

            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 0
                text: qsTr("Properties")
                color: theme.brightForeground
                font.pixelSize: 13
                font.letterSpacing: 1.5
                font.capitalization: Font.AllUppercase
                font.weight: Font.Bold
            }

            Text {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: "×"
                color: closeMouse.containsMouse ? theme.brightForeground : theme.muted
                font.pixelSize: 16

                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    anchors.margins: -6
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dialog.close()
                }
            }

        }

        Column {
            id: body

            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.top: header.bottom
            anchors.topMargin: 14
            spacing: 0

            Text {
                width: parent.width
                text: dialog.info.name || dialog.filePath
                color: theme.brightForeground
                font.pixelSize: 14
                elide: Text.ElideMiddle
            }

            Text {
                width: parent.width
                text: dialog.info.path || ""
                color: theme.muted
                font.pixelSize: 9
                elide: Text.ElideMiddle
            }

            Item { width: 1; height: 6 }

            Repeater {
                model: dialog.rows

                delegate: Item {
                    width: body.width
                    height: modelData.hidden === true ? 0 : 28
                    visible: modelData.hidden !== true


                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 100
                        text: modelData.label
                        color: theme.muted
                        font.pixelSize: 9
                        font.letterSpacing: .8
                        font.capitalization: Font.AllUppercase
                    }

                    Text {
                        id: valueText
                        anchors.left: parent.left
                        anchors.leftMargin: 110
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.value
                        color: theme.foreground
                        font.pixelSize: 11
                        elide: Text.ElideMiddle

                        ToolTip.visible: valueMouse.containsMouse
                        ToolTip.text: modelData.value
                        ToolTip.delay: 600
                    }

                    MouseArea {
                        id: valueMouse
                        anchors.fill: parent
                        anchors.leftMargin: 110
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                    }
                }
            }
        }

        Rectangle {
            id: footer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 48
            color: theme.darkerBackground


            Row {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                ActionButton {
                    text: qsTr("Open location")
                    enabled: (dialog.info.location || "").length > 0
                    onClicked: {
                        backend.goTo(dialog.info.location)
                        dialog.close()
                    }
                }

                ActionButton {
                    text: qsTr("Close")
                    primary: true
                    onClicked: dialog.close()
                }
            }
        }
    }

    Connections {
        target: backend

        function onPropertiesReady(result) {
            if (result.path === dialog.filePath)
                dialog.info = result
        }
    }
}

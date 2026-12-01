import QtQuick

// Details for the current entry, with a picture for images and a few lines for
// text files, so a quick look never needs another application. Framed in the
// same one-pixel style as the rest of the window.
Item {
    id: root

    readonly property var info: backend.currentInfo
    readonly property bool hasEntry: backend.currentRow >= 0

    component DetailRow: Item {
        property string label: ""
        property string value: ""

        width: parent ? parent.width : 0
        height: visible ? Math.max(28, valueText.implicitHeight + 12) : 0
        visible: value.length > 0

        Text {
            id: labelText
            width: 70
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.topMargin: 6
            text: parent.label
            color: theme.muted
            font.pixelSize: 9
            font.letterSpacing: .6
            font.capitalization: Font.AllUppercase
        }

        Text {
            id: valueText
            anchors.left: labelText.right
            anchors.leftMargin: 8
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 4
            text: parent.value
            color: theme.foreground
            font.pixelSize: 10
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        }
    }

    component PanelCaption: Item {
        property string label: ""
        width: parent ? parent.width : 0
        height: 18

        Rectangle {
            anchors.fill: parent
            color: theme.darkerBackground
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 7
            anchors.verticalCenter: parent.verticalCenter
            text: "▪ " + parent.label
            color: theme.muted
            font.pixelSize: 8
            font.letterSpacing: 1
            font.capitalization: Font.AllUppercase
        }
    }

    Rectangle {
        anchors.fill: parent
        color: theme.darkBackground
    }

    Rectangle {
        anchors.left: parent.left
        width: 1
        height: parent.height
        color: Qt.rgba(0, 0, 0, .85)
    }

    Column {
        anchors.fill: parent
        spacing: 0

        Item {
            width: parent.width
            height: 28

            Rectangle {
                anchors.fill: parent
                color: theme.selection
            }

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 3
                color: theme.blue
            }

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: "▪ " + qsTr("Details")
                color: theme.blue
                font.pixelSize: 9
                font.letterSpacing: 1.2
                font.capitalization: Font.AllUppercase
            }
        }

        Item {
            width: parent.width
            height: parent.height - 29

            Flickable {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                contentWidth: width
                contentHeight: details.implicitHeight + 28
                clip: true
                visible: root.hasEntry
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: details
                    width: parent.width
                    y: 14
                    spacing: 12

                    Item {
                        width: parent.width
                        height: 64

                        FileGlyph {
                            anchors.centerIn: parent
                            size: 56
                            isDir: root.info.isDir === true
                            suffix: root.info.suffix || ""
                            isLink: root.info.isLink === true
                        }
                    }

                    Text {
                        width: parent.width
                        text: root.info.name || ""
                        color: theme.brightForeground
                        font.pixelSize: 13
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }

                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: kindLabel.implicitWidth + 16
                        height: 22

                        OrePlate {
                            fill: theme.darkerBackground
                        }

                        Text {
                            id: kindLabel
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: 0
                            anchors.verticalCenterOffset: 0
                            text: root.kindText()
                            color: theme.muted
                            font.pixelSize: 8
                            font.letterSpacing: .8
                            font.capitalization: Font.AllUppercase
                        }
                    }

                    OreFrame {
                        width: parent.width
                        height: 186
                        fill: theme.darkerBackground
                        line: Qt.rgba(0, 0, 0, .65)
                        sunken: true
                        visible: root.info.isImage === true

                        PanelCaption { label: qsTr("Preview") }

                        Image {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.margins: 6
                            anchors.topMargin: 19
                            source: root.info.isImage === true ? backend.fileUrl(root.info.path) : ""
                            asynchronous: true
                            cache: true
                            fillMode: Image.PreserveAspectFit
                            sourceSize.width: 512
                            sourceSize.height: 512
                        }
                    }

                    OreFrame {
                        width: parent.width
                        height: Math.min(210, Math.max(76, previewText.implicitHeight + 40))
                        fill: theme.darkerBackground
                        line: Qt.rgba(0, 0, 0, .65)
                        sunken: true
                        visible: (root.info.preview || "").length > 0

                        PanelCaption { label: qsTr("Text") }

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 8
                            anchors.topMargin: 19
                            contentWidth: width
                            contentHeight: previewText.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Text {
                                id: previewText
                                width: parent.width
                                text: root.info.preview || ""
                                color: theme.muted
                                font.pixelSize: 9
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                textFormat: Text.PlainText
                            }
                        }
                    }

                    DetailRow {
                        label: qsTr("Size")
                        value: root.info.sizeText || ""
                        visible: root.info.isDir !== true
                    }

                    DetailRow {
                        label: qsTr("Modified")
                        value: root.info.modifiedText || ""
                    }

                    DetailRow {
                        label: qsTr("Location")
                        value: root.info.path || ""
                    }

                    DetailRow {
                        label: qsTr("Link to")
                        value: root.info.linkTarget || ""
                        visible: root.info.isLink === true
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                width: parent.width - 36
                visible: !root.hasEntry
                spacing: 10

                FileGlyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    size: 34
                    kind: "file"
                    opacity: .5
                }

                Text {
                    width: parent.width
                    text: qsTr("Select a file to see its details")
                    color: theme.muted
                    font.pixelSize: 10
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    function kindText() {
        if (!root.hasEntry)
            return ""
        if (root.info.isDir === true)
            return qsTr("Folder")
        if ((root.info.suffix || "").length > 0)
            return qsTr("%1 file").arg(root.info.suffix.toUpperCase())
        return qsTr("File")
    }
}

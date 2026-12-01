import QtQuick

// An Ore UI plate used as a button background. The caller draws its label on
// top; the plate is flat, so the label is simply centred.
Item {
    id: plate

    property color fill: theme.selection
    property color outline: Qt.rgba(0, 0, 0, .85)
    property bool pressed: false

    anchors.fill: parent

    OreCube {
        anchors.fill: parent
        fill: plate.fill
        outline: plate.outline
        pressed: plate.pressed
    }
}

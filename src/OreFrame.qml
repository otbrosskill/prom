import QtQuick

// An Ore UI panel: a solid fill with a one-pixel outline. Raised and sunken
// panels differ only by the fill the caller picks; there is no bevel, gradient
// or shadow. Declared children live inside the outline, clipped to it.
Item {
    id: frame

    default property alias content: body.data

    property bool sunken: false
    property color fill: theme.darkBackground
    property color line: Qt.rgba(0, 0, 0, .80)

    Rectangle {
        anchors.fill: parent
        color: frame.fill
        border.width: 1
        border.color: frame.line
    }

    Item {
        id: body
        anchors.fill: parent
        anchors.margins: 1
        clip: true
    }
}

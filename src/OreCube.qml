import QtQuick

// A flat Ore UI plate: a solid fill with a one-pixel outline. Callers choose a
// darker fill for the pressed and active states; the plate itself has no bevel,
// gradient or shadow.
Rectangle {
    id: cube

    property color fill: theme.selection
    property color outline: Qt.rgba(0, 0, 0, .85)
    property bool pressed: false

    anchors.fill: parent
    color: cube.fill
    border.width: 1
    border.color: cube.outline
}

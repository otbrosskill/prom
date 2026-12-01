import QtQuick

// A flat Ore UI button: a solid plate with a one-pixel outline and an
// uppercase letter-spaced label. Primary takes the desktop accent, secondary
// the light neutral that Bedrock uses for its menu buttons.
Item {
    id: button

    property string text: ""
    property bool primary: false
    property bool danger: false
    property bool positive: false
    signal clicked()

    implicitWidth: Math.max(92, label.implicitWidth + 30)
    implicitHeight: 30
    opacity: enabled ? 1 : .45

    readonly property bool hot: mouse.containsMouse && button.enabled
    readonly property color baseFill: button.primary ? theme.accent
                                   : button.danger ? theme.danger
                                   : button.positive ? theme.green
                                   : theme.foreground
    readonly property color faceFill: !button.enabled ? theme.selection
                                    : mouse.pressed ? Qt.darker(button.baseFill, 1.22)
                                    : button.hot ? Qt.lighter(button.baseFill, 1.10)
                                    : button.baseFill

    OrePlate {
        fill: button.faceFill
        pressed: mouse.pressed && button.enabled
    }

    Text {
        id: label
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: 0
        anchors.verticalCenterOffset: 0
        text: button.text
        color: button.enabled ? theme.background : theme.muted
        font.pixelSize: 11
        font.letterSpacing: 1.2
        font.capitalization: Font.AllUppercase
        font.weight: Font.Bold
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: if (button.enabled) button.clicked()
    }
}

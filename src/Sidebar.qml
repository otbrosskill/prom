import QtQuick
import QtQuick.Controls
import "drop.js" as Drop

// Places on the left: the folders people actually use, mounted disks, and
// folders the user pinned themselves. Each row carries a pixel glyph, so the
// sidebar reads at a glance without stealing attention from the file list.
Item {
    id: root

    signal emptyTrashRequested()
    signal menuClosed()

    // Reading the places list keeps the "add" row in sync: isPlace() alone
    // would not notify QML when the list changes.
    readonly property var currentPinned: backend.places.some(place => place.path === backend.path)

    Rectangle {
        anchors.fill: parent
        color: theme.darkerBackground
    }

    // A one-pixel right border separates the sidebar from the file area.
    Rectangle {
        anchors.right: parent.right
        width: 1
        height: parent.height
        color: Qt.rgba(0, 0, 0, .85)
        z: 20
    }

    component SectionLabel: Item {
        id: section

        property string label: ""

        width: parent ? parent.width : 0
        height: 28

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 5
            text: "▪ " + section.label
            color: theme.muted
            font.pixelSize: 9
            font.letterSpacing: 1.2
            font.capitalization: Font.AllUppercase
        }
    }

    component MenuRow: Rectangle {
        id: menuRow

        property string label: ""
        property bool danger: false
        signal triggered()

        width: parent ? parent.width : 0
        height: 24
        color: menuRow.enabled && menuHover.containsMouse ? theme.selection : "transparent"

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 9
            anchors.right: parent.right
            anchors.rightMargin: 9
            anchors.verticalCenter: parent.verticalCenter
            text: menuRow.label
            color: !menuRow.enabled ? theme.muted : (menuRow.danger ? theme.danger : theme.foreground)
            opacity: menuRow.enabled ? 1 : .55
            font.pixelSize: 11
            elide: Text.ElideRight
        }

        MouseArea {
            id: menuHover
            anchors.fill: parent
            hoverEnabled: true
            enabled: menuRow.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                placeMenu.close()
                menuRow.triggered()
            }
        }
    }

    component MenuDivider: Item {
        width: parent ? parent.width : 0
        height: 5

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: Qt.rgba(0, 0, 0, .45)
        }
    }

    component PlaceRow: Item {
        id: row

        property string label: ""
        property string placePath: ""
        property string kind: ""
        property bool active: false
        property bool pinned: false
        property string device: ""
        property bool mounted: true
        property string sizeText: ""
        property string detail: ""
        property bool dropHover: false

        width: parent ? parent.width : 0
        height: 30

        OrePlate {
            anchors.fill: parent
            visible: row.active
            fill: row.kind === "trash" ? theme.danger : theme.accent
        }

        Rectangle {
            anchors.fill: parent
            visible: !row.active
            color: hover.hovered ? theme.selection : "transparent"

            Rectangle {
                visible: hover.hovered
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 2
                color: theme.accent
            }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            visible: row.dropHover
            color: "transparent"
            border.width: 1
            border.color: theme.accent
        }

        FileGlyph {
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            size: 16
            kind: row.kind
            inverted: row.active
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 40
            anchors.right: row.sizeText.length > 0 ? sizeLabel.left : parent.right
            anchors.rightMargin: row.sizeText.length > 0 ? 8 : 10
            anchors.verticalCenter: parent.verticalCenter
            text: row.label
            color: row.active
                ? theme.accentForeground
                : (row.kind === "trash"
                    ? theme.danger
                    : (row.mounted ? theme.foreground : theme.muted))
            font.pixelSize: 12
            elide: Text.ElideRight
        }

        // A small LED tells a mounted disk from one that is only present.
        Rectangle {
            visible: row.kind === "disk"
            anchors.right: sizeLabel.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: 5
            height: 5
            color: row.mounted
                ? (row.active ? theme.accentForeground : theme.accent)
                : "transparent"
            border.width: 1
            border.color: row.active
                ? theme.accentForeground
                : (row.mounted ? theme.accent : theme.muted)
            opacity: row.mounted ? 1 : .55
        }

        Text {
            id: sizeLabel
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: row.sizeText.length > 0
            text: row.sizeText
            color: row.active ? theme.accentForeground : theme.muted
            opacity: row.active ? .85 : .9
            font.pixelSize: 9
        }

        HoverHandler { id: hover }

        ToolTip.visible: hover.hovered && row.detail.length > 0
        ToolTip.text: row.detail
        ToolTip.delay: 700

        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            enabled: row.mounted !== false && row.placePath.length > 0
            onEntered: (drag) => {
                row.dropHover = true
                drag.accept()
            }
            onExited: row.dropHover = false
            onDropped: (drop) => {
                row.dropHover = false
                if (row.kind === "trash")
                    backend.dropToTrash(Drop.paths(drop))
                else
                    Drop.handle(backend, drop, row.placePath)
                drop.accept()
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) {
                    root.openPlaceMenu(row)
                    return
                }
                if (row.kind === "trash") {
                    if (!row.active)
                        backend.goTo(row.placePath)
                    root.openPlaceMenu(row)
                    return
                }
                if (row.mounted === false) {
                    backend.openVolume(row.placePath, row.device)
                    return
                }
                if (!row.active)
                    backend.goTo(row.placePath)
            }
        }
    }

    component AddRow: Item {
        id: addRow

        width: parent ? parent.width : 0
        height: 30
        visible: !root.currentPinned

        Rectangle {
            anchors.fill: parent
            color: addHover.hovered ? theme.selection : "transparent"
        }

        Text {
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            text: "+"
            color: theme.accent
            font.pixelSize: 15
            horizontalAlignment: Text.AlignHCenter
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 40
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Add current folder")
            color: theme.muted
            font.pixelSize: 11
            elide: Text.ElideRight
        }

        HoverHandler { id: addHover }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: backend.addPlace(backend.path)
        }
    }

    // The sidebar header lines up with the file list header, so the three
    // columns read as one Ore UI panel row.
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 28
        color: theme.selection


        Text {
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: "▪ " + qsTr("Places")
            color: theme.muted
            font.pixelSize: 9
            font.letterSpacing: 1.2
            font.capitalization: Font.AllUppercase
        }

    }

    Flickable {
        id: scroller
        anchors.fill: parent
        anchors.topMargin: 28
        contentWidth: width
        contentHeight: sideColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: sideColumn
            width: scroller.width - 5
            spacing: 0

            Repeater {
                model: backend.places
                delegate: PlaceRow {
                    label: modelData.label
                    placePath: modelData.path
                    kind: modelData.kind || ""
                    active: backend.path === modelData.path
                    pinned: true
                }
            }

            AddRow {}

            SectionLabel {
                visible: backend.volumes.length > 0
                label: qsTr("Disks") + " · " + backend.volumes.length
            }

            Repeater {
                model: backend.volumes
                delegate: PlaceRow {
                    label: modelData.label
                    placePath: modelData.path || ""
                    kind: modelData.kind || "disk"
                    device: modelData.device || ""
                    mounted: modelData.mounted === undefined ? true : modelData.mounted
                    sizeText: modelData.sizeText || ""
                    detail: [modelData.device || "",
                             modelData.fstype || "",
                             modelData.sizeText || "",
                             modelData.mounted ? qsTr("mounted") : qsTr("not mounted")]
                            .filter(function(part) { return part.length > 0 })
                            .join(" · ")
                    active: modelData.path !== "" && backend.path === modelData.path
                    pinned: false
                }
            }
        }
    }

    // A place menu opens beside the sidebar. The trash gets its own item for
    // emptying, and every folder can be pinned or unpinned.
    Popup {
        id: placeMenu

        parent: Overlay.overlay
        modal: false
        focus: true
        dim: false
        padding: 0
        width: 240
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property string placePath: ""
        property string placeKind: ""
        property string device: ""
        property bool isTrash: false
        property bool isVolume: false
        property bool isMounted: true
        property bool isCurrent: false

        background: OreFrame {
            fill: theme.darkBackground
            line: Qt.rgba(0, 0, 0, .70)
        }

        onClosed: root.menuClosed()
        onOpened: menuColumn.forceActiveFocus()

        function openFor(row) {
            placePath = row.placePath
            placeKind = row.kind
            device = row.device
            isTrash = row.kind === "trash"
            isVolume = !row.pinned
            isMounted = row.mounted !== false
            isCurrent = backend.path === row.placePath

            const overlay = placeMenu.parent
            const point = row.mapToItem(overlay, row.width - 60, row.height)
            const approximateHeight = isTrash ? 60 : (isVolume ? (isMounted ? 82 : 58) : 100)
            x = Math.max(4, Math.min(point.x, overlay.width - width - 4))
            y = Math.max(4, Math.min(point.y, overlay.height - approximateHeight - 4))
            open()
        }

        contentItem: Item {
            implicitWidth: placeMenu.width
            implicitHeight: menuColumn.implicitHeight + 6

            Column {
                id: menuColumn
                x: 1
                y: 5
                width: placeMenu.width - 6
                spacing: 0
                focus: true
                Keys.onEscapePressed: placeMenu.close()

                MenuRow {
                    label: placeMenu.isVolume && !placeMenu.isMounted
                        ? qsTr("Mount") : qsTr("Open")
                    enabled: !placeMenu.isCurrent
                             || (placeMenu.isVolume && !placeMenu.isMounted)
                    onTriggered: {
                        if (placeMenu.isVolume)
                            backend.openVolume(placeMenu.placePath, placeMenu.device)
                        else
                            backend.goTo(placeMenu.placePath)
                    }
                }

                MenuRow {
                    label: qsTr("Unmount")
                    visible: placeMenu.isVolume && placeMenu.isMounted
                    onTriggered: backend.unmountVolume(placeMenu.placePath, placeMenu.device)
                }

                MenuDivider {
                    visible: placeMenu.isVolume
                }

                MenuRow {
                    label: qsTr("Refresh disks")
                    visible: placeMenu.isVolume
                    onTriggered: backend.refreshVolumes()
                }

                MenuRow {
                    label: qsTr("Add current folder")
                    visible: !placeMenu.isTrash && !placeMenu.isVolume
                    enabled: !root.currentPinned
                    onTriggered: backend.addPlace(backend.path)
                }

                MenuDivider {
                    visible: !placeMenu.isTrash && !placeMenu.isVolume
                }

                MenuRow {
                    label: qsTr("Remove from sidebar")
                    visible: !placeMenu.isTrash && !placeMenu.isVolume
                    danger: true
                    onTriggered: backend.removePlace(placeMenu.placePath)
                }

                MenuRow {
                    label: qsTr("Empty Trash")
                    visible: placeMenu.isTrash
                    danger: true
                    onTriggered: root.emptyTrashRequested()
                }
            }
        }
    }

    function openPlaceMenu(row) {
        placeMenu.openFor(row)
    }
}

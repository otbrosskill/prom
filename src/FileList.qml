import QtQuick
import QtQuick.Controls
import "drop.js" as Drop

// The file list. Columns and rows share widths so names, sizes, and dates line
// up. A numbered gutter and one-pixel rules give it the look of a terminal.
Item {
    id: root

    signal renameRequested()
    signal newFolderRequested()
    signal newFileRequested()
    signal openWithRequested()
    signal permanentDeleteRequested()
    signal emptyTrashRequested()
    signal propertiesRequested(string path)

    readonly property int sizeWidth: 88
    readonly property int dateWidth: width >= 620 ? 140 : 0
    readonly property int typeWidth: width >= 900 ? 96 : 0
    readonly property int indexWidth: 36
    readonly property int nameX: 64
    readonly property int rightMargin: 14
    readonly property int dateX: width - dateWidth - rightMargin
    readonly property int sizeX: dateX - sizeWidth - (dateWidth > 0 ? 10 : 0)
    readonly property int typeX: sizeX - typeWidth - (typeWidth > 0 ? 10 : 0)
    readonly property int nameWidth: Math.max(20,
        (typeWidth > 0 ? typeX : sizeX) - nameX - 10)
    readonly property color accentColor: theme.accent
    property int menuRow: -1
    property int lastCurrent: -1
    readonly property bool menuOpen: contextMenu.visible
    readonly property bool currentIsDir: backend.currentInfo.isDir === true
    readonly property bool currentPinned: backend.places.some(place => place.path === root.currentEntryPath())
    readonly property bool folderPinned: backend.places.some(place => place.path === backend.path)
    readonly property bool currentIsArchive: ["zip", "7z", "rar", "tar", "gz", "xz", "bz2",
                                              "zst", "tgz", "txz"].indexOf(
                                                  (backend.currentInfo.suffix || "").toLowerCase()) >= 0
    readonly property bool gridMode: backend.viewMode === "grid"
    readonly property int tileMinWidth: 132
    readonly property int tileHeight: 122
    readonly property int tileSpacing: 8
    readonly property int tilePadding: 12
    readonly property int gridColumns: Math.max(1, Math.floor(
        (width - tilePadding * 2 + tileSpacing) / (tileMinWidth + tileSpacing)))
    readonly property int tileWidth: Math.max(tileMinWidth,
        Math.floor((width - tilePadding * 2 + tileSpacing) / gridColumns) - tileSpacing)

    // Rubber-band selection, the way Explorer lets a drag over empty space
    // sweep up several files at once.
    property point bandStart: Qt.point(0, 0)
    property point bandEnd: Qt.point(0, 0)
    property bool banding: false
    property bool marqueeActive: false

    function bandRect() {
        return Qt.rect(Math.min(bandStart.x, bandEnd.x),
                       Math.min(bandStart.y, bandEnd.y),
                       Math.abs(bandStart.x - bandEnd.x),
                       Math.abs(bandStart.y - bandEnd.y))
    }

    function bandSelect(view) {
        const r = bandRect()
        const paths = []
        for (let i = 0; i < backend.count; ++i) {
            const item = view.itemAtIndex(i)
            if (!item || item.path === undefined)
                continue
            if (item.x < r.x + r.width && item.x + item.width > r.x
                    && item.y < r.y + r.height && item.y + item.height > r.y)
                paths.push(item.path)
        }
        backend.selectPaths(paths)
    }

    // Internal and external drops both arrive as file URLs; drop.js decides
    // whether the operation is a move or a copy.
    function handleDrop(drop, targetPath) {
        Drop.handle(backend, drop, targetPath)
    }

    focus: true

    component HeaderCell: Item {
        property string label: ""
        property string field: ""
        property bool rightAligned: false

        Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: parent.rightAligned ? Text.AlignRight : Text.AlignLeft
            text: parent.label + (backend.sortField === parent.field
                                  ? (backend.sortAscending ? "  ▲" : "  ▼") : "")
            color: backend.sortField === parent.field ? theme.brightForeground : theme.muted
            font.pixelSize: 9
            font.letterSpacing: 1.2
            font.capitalization: Font.AllUppercase
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: backend.sortBy(parent.field)
        }
    }

    function forceFocus() {
        root.forceActiveFocus()
    }

    function currentEntryPath() {
        return backend.currentInfo.path || ""
    }

    function revealCurrent() {
        const row = backend.currentRow
        if (row < 0)
            return
        if (root.gridMode)
            grid.positionViewAtIndex(row, GridView.Contain)
        else
            list.positionViewAtIndex(row, ListView.Contain)
    }

    function rowNumber(index) {
        const value = index + 1
        return value < 10 ? "00" + value : value < 100 ? "0" + value : "" + value
    }

    // A single click opens. The second click of a double click lands in the
    // folder that just opened, so ignore it for a moment.
    property double lastOpenAt: 0
    function openItem(index) {
        const now = Date.now()
        if (now - lastOpenAt < 400)
            return
        lastOpenAt = now
        backend.open(index)
    }

    Component.onCompleted: {
        lastCurrent = backend.currentRow
        revealCurrent()
    }

    Connections {
        target: backend
        function onSelectionChanged() {
            if (backend.currentRow !== root.lastCurrent) {
                root.lastCurrent = backend.currentRow
                root.revealCurrent()
            }
        }
        function onViewModeChanged() {
            Qt.callLater(root.revealCurrent)
        }
    }

    // A watcher refresh resets the model; keep the scroll position instead of
    // snapping a long list back to the top.
    property real savedY: 0
    Connections {
        target: backend
        function onModelAboutToBeReset() { root.savedY = list.contentY }
        function onModelReset() {
            list.contentY = Math.min(root.savedY, Math.max(0, list.contentHeight - list.height))
        }
    }

    Rectangle {
        anchors.fill: parent
        color: theme.background
    }

    DropArea {
        id: backgroundDrop
        anchors.fill: parent
        anchors.topMargin: 29
        z: -1
        keys: ["text/uri-list"]
        onDropped: (drop) => root.handleDrop(drop, backend.path)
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

            HeaderCell {
                x: 8
                width: root.indexWidth - 14
                height: parent.height
                visible: !root.gridMode
                label: "#"
                rightAligned: true
            }

            HeaderCell {
                x: root.nameX
                width: root.nameWidth
                height: parent.height
                visible: !root.gridMode
                label: qsTr("Name")
                field: "name"
            }

            HeaderCell {
                x: root.typeX
                width: root.typeWidth
                height: parent.height
                visible: !root.gridMode && root.typeWidth > 0
                label: qsTr("Type")
                field: "type"
            }

            HeaderCell {
                x: root.sizeX
                width: root.sizeWidth
                height: parent.height
                visible: !root.gridMode
                label: qsTr("Size")
                field: "size"
                rightAligned: true
            }

            HeaderCell {
                x: root.dateX
                width: root.dateWidth
                height: parent.height
                visible: !root.gridMode && root.dateWidth > 0
                label: qsTr("Modified")
                field: "modified"
                rightAligned: true
            }

            // The tile view keeps the same header band, so both modes start
            // at the same place and the count marks the end of the grid.
            Text {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                visible: root.gridMode
                text: "▪ " + qsTr("Tiles")
                color: theme.muted
                font.pixelSize: 9
                font.letterSpacing: 1.2
                font.capitalization: Font.AllUppercase
            }

            Text {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                visible: root.gridMode
                text: qsTr("%n items", "", backend.count)
                color: theme.muted
                font.pixelSize: 9
                font.letterSpacing: .8
            }
        }

        ListView {
            id: list
            width: parent.width
            height: parent.height - 29
            visible: !root.gridMode
            model: backend
            clip: true
            // Rows and the empty background handle presses themselves, so the
            // list can stay interactive for the wheel without flicking on a
            // rubber-band drag.
            interactive: true
            boundsBehavior: Flickable.StopAtBounds

            ScrollBar.vertical: ScrollBar {
                id: vbar
                policy: ScrollBar.AsNeeded

                contentItem: Rectangle {
                    implicitWidth: 8
                    implicitHeight: 12
                    color: vbar.pressed ? theme.accent
                                        : vbar.hovered ? theme.muted : theme.lighterBackground
                    border.width: 1
                    border.color: theme.darkerBackground
                }

                background: Rectangle {
                    implicitWidth: 10
                    color: "transparent"
                    border.width: 1
                    border.color: theme.darkBackground
                }
            }

            // Empty space below the rows still belongs to the folder, so a
            // right click there creates items instead of acting on a file.
            MouseArea {
                z: -1
                width: list.width
                height: Math.max(list.height, list.contentHeight)
                acceptedButtons: Qt.LeftButton | Qt.RightButton

                onPressed: (mouse) => {
                    if (mouse.button !== Qt.LeftButton)
                        return
                    root.bandStart = Qt.point(mouse.x, mouse.y)
                    root.bandEnd = root.bandStart
                    root.banding = true
                    root.marqueeActive = false
                }

                onPositionChanged: (mouse) => {
                    if (!root.banding)
                        return
                    root.bandEnd = Qt.point(mouse.x, mouse.y)
                    if (Math.abs(root.bandEnd.x - root.bandStart.x) > 3
                            || Math.abs(root.bandEnd.y - root.bandStart.y) > 3)
                        root.marqueeActive = true
                    if (root.marqueeActive)
                        root.bandSelect(list)
                }

                onReleased: (mouse) => {
                    if (mouse.button !== Qt.LeftButton)
                        return
                    if (!root.marqueeActive)
                        backend.selectNone()
                    root.banding = false
                    root.marqueeActive = false
                }

                onClicked: (mouse) => {
                    if (mouse.button !== Qt.RightButton)
                        return
                    root.menuRow = -1
                    contextMenu.openAt(mapToItem(Overlay.overlay, mouse.x, mouse.y), true)
                }
            }

            Rectangle {
                z: 10
                visible: root.marqueeActive && !root.gridMode
                x: Math.min(root.bandStart.x, root.bandEnd.x)
                y: Math.min(root.bandStart.y, root.bandEnd.y)
                width: Math.abs(root.bandStart.x - root.bandEnd.x)
                height: Math.abs(root.bandStart.y - root.bandEnd.y)
                color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, .14)
                border.width: 1
                border.color: theme.accent
            }

            // A visible end cap: the header says where the list starts, this
            // strip says where it stops, even when the folder is short.
            footer: Item {
                width: list.width
                height: backend.count > 0 ? 30 : 0

                Text {
                    anchors.centerIn: parent
                    text: "· · ·  " + qsTr("End of list") + "  · · ·"
                    color: theme.muted
                    opacity: .75
                    font.pixelSize: 8
                    font.letterSpacing: 1
                    font.capitalization: Font.AllUppercase
                }
            }

            delegate: Item {
                id: row

                required property int index
                required property string name
                required property string path
                required property string relative
                required property bool isDir
                required property bool isLink
                required property string suffix
                required property string sizeText
                required property string modifiedText
                required property bool selected

                property var dragPaths: []
                property bool dropHover: false

                Drag.active: rowMouse.drag.active
                Drag.source: row
                Drag.hotSpot: Qt.point(20, 17)
                // Qt parses text/uri-list strings as RFC 2483 line lists and
                // exposes them as real URLs, so external apps and DropArea.urls
                // both see proper file URLs.
                Drag.mimeData: ({ "text/uri-list": row.dragPaths.join("\r\n") })
                Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
                Drag.proposedAction: Qt.MoveAction
                Drag.dragType: Drag.Automatic

                readonly property bool current: index === backend.currentRow
                readonly property bool hovered: hover.hovered
                readonly property color mainColor: current ? theme.accentForeground
                                                          : selected ? theme.accent
                                                                     : theme.foreground
                readonly property color metaColor: current ? theme.accentForeground
                                                           : theme.muted

                width: list.width
                height: 34

                Item {
                    id: dragProxy
                    width: 1
                    height: 1
                    visible: false
                }

                OrePlate {
                    anchors.fill: parent
                    anchors.leftMargin: 1
                    anchors.rightMargin: 4
                    anchors.topMargin: 1
                    anchors.bottomMargin: 1
                    visible: row.current
                    fill: root.accentColor
                }

                Rectangle {
                    anchors.fill: parent
                    visible: !row.current
                    color: row.selected
                        ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, .22)
                        : row.hovered
                            ? Qt.rgba(1, 1, 1, .04)
                            : "transparent"
                }

                Rectangle {
                    visible: row.selected && !row.current
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 2
                    color: theme.accent
                }

                Text {
                    id: number
                    x: 8
                    width: root.indexWidth - 14
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: root.rowNumber(row.index)
                    color: row.current ? theme.accentForeground : theme.muted
                    opacity: row.current ? .8 : .65
                    font.pixelSize: 9
                }

                FileGlyph {
                    x: root.indexWidth + 8
                    anchors.verticalCenter: parent.verticalCenter
                    size: 18
                    isDir: row.isDir
                    suffix: row.suffix
                    isLink: row.isLink
                    inverted: row.current
                }

                Text {
                    id: nameText
                    x: root.nameX
                    width: root.nameWidth
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.name + (row.isLink ? "  ↗" : "")
                    color: row.mainColor
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }

                // Search results show where the file lives, so two files with
                // the same name are still distinguishable.
                Text {
                    x: nameText.x + nameText.contentWidth + 10
                    width: Math.max(0, (root.typeWidth > 0 ? root.typeX : root.sizeX) - x - 12)
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.relative.length > 0 && width > 0
                    text: row.relative
                    color: row.metaColor
                    opacity: .8
                    font.pixelSize: 10
                    elide: Text.ElideMiddle
                }

                Text {
                    x: root.typeX
                    width: root.typeWidth
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.typeWidth > 0
                    text: row.isDir
                        ? qsTr("Folder")
                        : (row.suffix.length > 0
                            ? row.suffix.toUpperCase() + " " + qsTr("file")
                            : qsTr("File"))
                    color: row.metaColor
                    opacity: row.current ? .75 : 1
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }

                Text {
                    x: root.sizeX
                    width: root.sizeWidth
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: row.isDir && row.sizeText.length === 0 ? "—" : row.sizeText
                    color: row.metaColor
                    opacity: row.current ? .75 : 1
                    font.pixelSize: 10
                }

                Text {
                    x: root.dateX
                    width: root.dateWidth
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.dateWidth > 0
                    horizontalAlignment: Text.AlignRight
                    text: row.modifiedText
                    color: row.metaColor
                    opacity: row.current ? .75 : 1
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }

                HoverHandler { id: hover }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    drag.target: dragProxy
                    drag.threshold: 8

                    onPressed: (mouse) => {
                        if (mouse.button !== Qt.LeftButton)
                            return
                        const selectModifiers = Qt.ControlModifier | Qt.ShiftModifier
                        if ((mouse.modifiers & selectModifiers) === 0 && !row.selected)
                            backend.select(row.index)
                        row.dragPaths = backend.selectedUrls()
                    }

                    onClicked: (mouse) => {
                        if (mouse.button === Qt.RightButton) {
                            if (!row.selected)
                                backend.select(row.index)
                            root.menuRow = row.index
                            contextMenu.openAt(mapToItem(Overlay.overlay, mouse.x, mouse.y))
                            return
                        }
                        const toggle = (mouse.modifiers & Qt.ControlModifier) !== 0
                        const range = (mouse.modifiers & Qt.ShiftModifier) !== 0
                        if (toggle || range) {
                            backend.select(row.index, toggle, range)
                            return
                        }
                        root.openItem(row.index)
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    visible: row.dropHover
                    color: "transparent"
                    border.width: 2
                    border.color: theme.accent
                }

                DropArea {
                    anchors.fill: parent
                    keys: ["text/uri-list"]
                    enabled: row.isDir

                    onEntered: (drag) => {
                        if (drag.source === row)
                            return
                        row.dropHover = true
                        drag.accept()
                    }
                    onExited: row.dropHover = false
                    onDropped: (drop) => {
                        row.dropHover = false
                        if (drop.source === row)
                            return
                        root.handleDrop(drop, row.path)
                        drop.accept()
                    }
                }
            }
        }

        // The same model as a wall of Ore tiles. Each tile is a small block:
        // icon, name, and size, with the current item lifted in the accent
        // and a check mark on every other selected item.
        GridView {
            id: grid
            width: parent.width
            height: parent.height - 29
            visible: root.gridMode
            model: backend
            clip: true
            interactive: true
            boundsBehavior: Flickable.StopAtBounds
            cellWidth: root.tileWidth
            cellHeight: root.tileHeight
            leftMargin: root.tilePadding
            rightMargin: 4
            topMargin: 10
            bottomMargin: 10
            cacheBuffer: 400

            ScrollBar.vertical: ScrollBar {
                id: gbar
                policy: ScrollBar.AsNeeded

                contentItem: Rectangle {
                    implicitWidth: 8
                    implicitHeight: 12
                    color: gbar.pressed ? theme.accent
                                        : gbar.hovered ? theme.muted : theme.lighterBackground
                    border.width: 1
                    border.color: theme.darkerBackground
                }

                background: Rectangle {
                    implicitWidth: 10
                    color: "transparent"
                    border.width: 1
                    border.color: theme.darkBackground
                }
            }

            MouseArea {
                z: -1
                width: grid.width
                height: Math.max(grid.height, grid.contentHeight)
                acceptedButtons: Qt.LeftButton | Qt.RightButton

                onPressed: (mouse) => {
                    if (mouse.button !== Qt.LeftButton)
                        return
                    root.bandStart = Qt.point(mouse.x, mouse.y)
                    root.bandEnd = root.bandStart
                    root.banding = true
                    root.marqueeActive = false
                }

                onPositionChanged: (mouse) => {
                    if (!root.banding)
                        return
                    root.bandEnd = Qt.point(mouse.x, mouse.y)
                    if (Math.abs(root.bandEnd.x - root.bandStart.x) > 3
                            || Math.abs(root.bandEnd.y - root.bandStart.y) > 3)
                        root.marqueeActive = true
                    if (root.marqueeActive)
                        root.bandSelect(grid)
                }

                onReleased: (mouse) => {
                    if (mouse.button !== Qt.LeftButton)
                        return
                    if (!root.marqueeActive)
                        backend.selectNone()
                    root.banding = false
                    root.marqueeActive = false
                }

                onClicked: (mouse) => {
                    if (mouse.button !== Qt.RightButton)
                        return
                    root.menuRow = -1
                    contextMenu.openAt(mapToItem(Overlay.overlay, mouse.x, mouse.y), true)
                }
            }

            Rectangle {
                z: 10
                visible: root.marqueeActive && root.gridMode
                x: Math.min(root.bandStart.x, root.bandEnd.x)
                y: Math.min(root.bandStart.y, root.bandEnd.y)
                width: Math.abs(root.bandStart.x - root.bandEnd.x)
                height: Math.abs(root.bandStart.y - root.bandEnd.y)
                color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, .14)
                border.width: 1
                border.color: theme.accent
            }

            footer: Item {
                width: grid.width
                height: backend.count > 0 ? 30 : 0

                Text {
                    anchors.centerIn: parent
                    text: "· · ·  " + qsTr("End of list") + "  · · ·"
                    color: theme.muted
                    opacity: .75
                    font.pixelSize: 8
                    font.letterSpacing: 1
                    font.capitalization: Font.AllUppercase
                }
            }

            delegate: Item {
                id: tile

                required property int index
                required property string name
                required property string path
                required property string relative
                required property bool isDir
                required property bool isLink
                required property string suffix
                required property string sizeText
                required property string modifiedText
                required property bool selected

                property var dragPaths: []
                property bool dropHover: false

                Drag.active: tileMouse.drag.active
                Drag.source: tile
                Drag.hotSpot: Qt.point(width / 2, height / 2)
                Drag.mimeData: ({ "text/uri-list": tile.dragPaths.join("\r\n") })
                Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
                Drag.proposedAction: Qt.MoveAction
                Drag.dragType: Drag.Automatic

                readonly property bool current: index === backend.currentRow
                readonly property bool hovered: tileHover.hovered
                readonly property color mainColor: current ? theme.accentForeground
                                                          : selected ? theme.accent
                                                                     : theme.foreground

                width: grid.cellWidth
                height: grid.cellHeight

                Item {
                    id: tileDragProxy
                    width: 1
                    height: 1
                    visible: false
                }

                OrePlate {
                    anchors.fill: parent
                    anchors.margins: 2
                    fill: tile.current ? theme.accent
                        : tile.selected ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, .18)
                        : tile.hovered ? Qt.rgba(1, 1, 1, .06)
                        : theme.darkBackground
                    outline: tile.current ? Qt.rgba(0, 0, 0, .85)
                        : tile.selected ? theme.accent
                        : "transparent"
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    visible: tile.dropHover
                    color: "transparent"
                    border.width: 2
                    border.color: theme.accent
                }

                Text {
                    x: 7
                    y: 5
                    text: root.rowNumber(tile.index)
                    color: tile.current ? theme.accentForeground : theme.muted
                    opacity: tile.current ? .8 : .55
                    font.pixelSize: 8
                }

                // A check badge is the quickest way to tell a selected tile
                // from the one that merely has keyboard focus.
                Rectangle {
                    visible: tile.selected && !tile.current
                    anchors.right: parent.right
                    anchors.rightMargin: 7
                    anchors.top: parent.top
                    anchors.topMargin: 6
                    width: 10
                    height: 10
                    color: theme.accent

                    Text {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: -1
                        anchors.verticalCenterOffset: 0
                        text: "✓"
                        color: theme.accentForeground
                        font.pixelSize: 8
                        font.weight: Font.Bold
                    }
                }

                FileGlyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 16
                    size: 44
                    isDir: tile.isDir
                    suffix: tile.suffix
                    isLink: tile.isLink
                    inverted: tile.current
                    thumbnailSource: root.gridMode ? backend.fileUrl(tile.path) : ""
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 70
                    width: parent.width - 16
                    height: 30
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignTop
                    text: tile.name + (tile.isLink ? "  ↗" : "")
                    color: tile.mainColor
                    font.pixelSize: 11
                    lineHeight: .9
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 102
                    width: parent.width - 16
                    horizontalAlignment: Text.AlignHCenter
                    text: tile.isDir ? qsTr("Folder") : tile.sizeText
                    color: tile.current ? theme.accentForeground : theme.muted
                    opacity: tile.current ? .8 : .9
                    font.pixelSize: 9
                    elide: Text.ElideRight
                }

                HoverHandler { id: tileHover }

                ToolTip.visible: tileHover.hovered
                ToolTip.text: tile.path
                ToolTip.delay: 800

                MouseArea {
                    id: tileMouse
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    drag.target: tileDragProxy
                    drag.threshold: 8

                    onPressed: (mouse) => {
                        if (mouse.button !== Qt.LeftButton)
                            return
                        const selectModifiers = Qt.ControlModifier | Qt.ShiftModifier
                        if ((mouse.modifiers & selectModifiers) === 0 && !tile.selected)
                            backend.select(tile.index)
                        tile.dragPaths = backend.selectedUrls()
                    }

                    onClicked: (mouse) => {
                        if (mouse.button === Qt.RightButton) {
                            if (!tile.selected)
                                backend.select(tile.index)
                            root.menuRow = tile.index
                            contextMenu.openAt(mapToItem(Overlay.overlay, mouse.x, mouse.y))
                            return
                        }
                        const toggle = (mouse.modifiers & Qt.ControlModifier) !== 0
                        const range = (mouse.modifiers & Qt.ShiftModifier) !== 0
                        if (toggle || range) {
                            backend.select(tile.index, toggle, range)
                            return
                        }
                        root.openItem(tile.index)
                    }
                }

                DropArea {
                    anchors.fill: parent
                    keys: ["text/uri-list"]
                    enabled: tile.isDir

                    onEntered: (drag) => {
                        if (drag.source === tile)
                            return
                        tile.dropHover = true
                        drag.accept()
                    }
                    onExited: tile.dropHover = false
                    onDropped: (drop) => {
                        tile.dropHover = false
                        if (drop.source === tile)
                            return
                        root.handleDrop(drop, tile.path)
                        drop.accept()
                    }
                }
            }
        }
    }

    Item {
        anchors.fill: parent
        anchors.topMargin: 29
        visible: backend.count === 0

        Column {
            anchors.centerIn: parent
            spacing: 10

            FileGlyph {
                anchors.horizontalCenter: parent.horizontalCenter
                size: 56
                isDir: true
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: backend.filter.length > 0
                    ? qsTr("No matching files")
                    : (backend.inTrash ? qsTr("The Trash is empty")
                                       : qsTr("This folder is empty"))
                color: theme.brightForeground
                font.pixelSize: 13
                font.letterSpacing: .5
            }

            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: backend.filter.length === 0 && !backend.inTrash
                width: emptyHint.implicitWidth + 16
                height: 22

                OrePlate {
                    fill: theme.darkerBackground
                }

                Text {
                    id: emptyHint
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: 0
                    anchors.verticalCenterOffset: 0
                    text: "Ctrl+Shift+N"
                    color: theme.muted
                    font.pixelSize: 9
                }
            }

            ActionButton {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: backend.filter.length > 0
                text: qsTr("Clear filter")
                onClicked: backend.filter = ""
            }
        }
    }

    // A compact menu drawn from plain rows. The Material MenuItem styles the
    // text out of view once its height is reduced, so prom keeps its own.
    component MenuRow: Rectangle {
        id: row

        property string label: ""
        property string hint: ""
        property bool danger: false
        property bool positive: false
        signal triggered()

        width: parent ? parent.width : 0
        height: 24
        color: row.enabled && contextMenu.hoverRow === row ? theme.selection : "transparent"

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 2
            visible: row.enabled && contextMenu.hoverRow === row
            color: theme.accent
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 9
            anchors.right: hintText.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: row.label
            color: row.enabled
                ? (row.danger ? theme.danger
                              : (row.positive ? theme.green : theme.foreground))
                : theme.muted
            opacity: row.enabled ? 1 : .55
            font.pixelSize: 11
            elide: Text.ElideRight
        }

        Text {
            id: hintText
            anchors.right: parent.right
            anchors.rightMargin: 9
            anchors.verticalCenter: parent.verticalCenter
            text: row.hint
            color: theme.muted
            opacity: row.enabled ? .9 : .4
            font.pixelSize: 8
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            enabled: row.enabled
            onEntered: contextMenu.hoverRow = row
            onClicked: {
                contextMenu.close()
                row.triggered()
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

    Item {
        id: contextMenu
        objectName: "contextMenu"
        parent: Overlay.overlay
        anchors.fill: parent
        visible: false
        focus: true
        z: 1000

        property bool backgroundMenu: false
        property point menuPoint: Qt.point(0, 0)
        property var hoverRow: null
        property var rows: backgroundMenu
                             ? (backend.inTrash
                                ? [backgroundRestoreAllRow, backgroundEmptyTrashRow,
                                   backgroundPropertiesRow, backgroundRefreshRow]
                                : [backgroundFolderRow, backgroundFileRow,
                                   backgroundTerminalRow, backgroundWindowRow,
                                   backgroundPasteRow, backgroundAddRow,
                                   selectAllRow, invertSelectionRow,
                                   sortNameRow, sortSizeRow, sortModifiedRow,
                                   sortTypeRow, sortDirectionRow,
                                   backgroundPropertiesRow, backgroundRefreshRow])
                             : (backend.inTrash
                                ? [openRow, openWithRow, restoreRow, trashRow,
                                   emptyTrashRow, propertiesRow, refreshRow]
                                : [openRow, openWithRow, openWindowRow, terminalRow,
                                   extractRow, compressRow,
                                   renameRow, copyRow, cutRow, pasteRow, copyPathRow,
                                   linkRow, addPlaceRow, trashRow, hiddenRow,
                                   propertiesRow, refreshRow])

        function openAt(point, onBackground) {
            backgroundMenu = onBackground === true
            hoverRow = rows.find(row => row.enabled && row.visible !== false) || null
            menuPoint = point
            visible = true
            forceActiveFocus()
        }

        function close() {
            visible = false
            hoverRow = null
            root.forceFocus()
        }

        function moveHover(step) {
            const available = rows.filter(row => row.enabled && row.visible !== false)
            if (available.length === 0)
                return
            let index = available.indexOf(hoverRow)
            index = index < 0 ? (step > 0 ? 0 : available.length - 1)
                              : (index + step + available.length) % available.length
            hoverRow = available[index]
        }

        function activateHover() {
            const row = hoverRow
            if (row && row.enabled && row.visible !== false) {
                close()
                row.triggered()
            }
        }

        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Down) {
                contextMenu.moveHover(1)
                event.accepted = true
            } else if (event.key === Qt.Key_Up) {
                contextMenu.moveHover(-1)
                event.accepted = true
            } else if (event.key === Qt.Key_Return
                       || event.key === Qt.Key_Enter
                       || event.key === Qt.Key_Space) {
                contextMenu.activateHover()
                event.accepted = true
            } else if (event.key === Qt.Key_Escape) {
                contextMenu.close()
                event.accepted = true
            }
        }

        // A full-window catcher closes the menu and keeps the click from
        // reaching the file under it.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: contextMenu.close()
        }

        OreFrame {
            id: panel
            x: Math.max(0, Math.min(contextMenu.menuPoint.x,
                                    contextMenu.width - width - 4))
            y: Math.max(0, Math.min(contextMenu.menuPoint.y,
                                    contextMenu.height - height - 4))
            width: 240
            height: (contextMenu.backgroundMenu ? backgroundColumn.implicitHeight
                                                : fileColumn.implicitHeight) + 12
            fill: theme.darkBackground
            line: Qt.rgba(0, 0, 0, .70)

            Column {
                id: fileColumn
                visible: !contextMenu.backgroundMenu
                anchors.fill: parent
                anchors.margins: 2

                MenuRow {
                    id: openRow
                    label: qsTr("Open")
                    hint: "Enter"
                    enabled: root.menuRow >= 0
                    onTriggered: backend.open(root.menuRow)
                }

                MenuRow {
                    id: openWithRow
                    label: qsTr("Open with")
                    hint: "Ctrl+Shift+O"
                    enabled: root.menuRow >= 0 && !backend.isDirectory(root.menuRow)
                    onTriggered: {
                        backend.select(root.menuRow)
                        root.openWithRequested()
                    }
                }

                MenuRow {
                    id: restoreRow
                    label: qsTr("Restore")
                    visible: backend.inTrash
                    enabled: root.menuRow >= 0
                    onTriggered: backend.restoreSelection()
                }

                MenuRow {
                    id: openWindowRow
                    label: qsTr("Open in new window")
                    visible: root.currentIsDir && !backend.inTrash
                    enabled: root.menuRow >= 0
                    onTriggered: backend.openInNewWindow(root.currentEntryPath())
                }

                MenuRow {
                    id: extractRow
                    label: qsTr("Extract here")
                    visible: root.currentIsArchive && !backend.inTrash
                    enabled: root.menuRow >= 0 && backend.selectedCount <= 1
                    onTriggered: backend.extractArchive(root.currentEntryPath())
                }

                MenuRow {
                    id: compressRow
                    label: qsTr("Compress")
                    visible: !backend.inTrash
                    enabled: backend.currentRow >= 0
                    onTriggered: backend.compressSelection()
                }

                MenuRow {
                    id: terminalRow
                    label: qsTr("Open terminal here")
                    visible: root.currentIsDir && !backend.inTrash
                    enabled: root.menuRow >= 0
                    onTriggered: backend.openTerminal(root.currentEntryPath())
                }

                MenuDivider { visible: !backend.inTrash }

                MenuRow {
                    id: renameRow
                    label: qsTr("Rename")
                    hint: "F2"
                    visible: !backend.inTrash
                    enabled: root.menuRow >= 0 && backend.selectedCount <= 1
                    onTriggered: {
                        backend.select(root.menuRow)
                        root.renameRequested()
                    }
                }

                MenuRow {
                    id: copyRow
                    label: qsTr("Copy")
                    hint: "Ctrl+C"
                    visible: !backend.inTrash
                    enabled: backend.currentRow >= 0
                    onTriggered: backend.copySelection()
                }

                MenuRow {
                    id: cutRow
                    label: qsTr("Cut")
                    hint: "Ctrl+X"
                    visible: !backend.inTrash
                    enabled: backend.currentRow >= 0
                    onTriggered: backend.cutSelection()
                }

                MenuRow {
                    id: pasteRow
                    label: qsTr("Paste")
                    hint: "Ctrl+V"
                    visible: !backend.inTrash
                    enabled: backend.clipboardCount > 0
                    onTriggered: backend.pasteAsync()
                }

                MenuRow {
                    id: copyPathRow
                    label: qsTr("Copy path")
                    visible: !backend.inTrash
                    enabled: root.menuRow >= 0
                    onTriggered: backend.copyPath(root.currentEntryPath())
                }

                MenuRow {
                    id: linkRow
                    label: qsTr("Create link")
                    visible: !backend.inTrash
                    enabled: root.menuRow >= 0
                    onTriggered: backend.createLink(root.currentEntryPath())
                }

                MenuRow {
                    id: addPlaceRow
                    label: qsTr("Add to sidebar")
                    visible: !backend.inTrash
                    enabled: root.currentIsDir && !root.currentPinned
                    onTriggered: backend.addPlace(root.currentEntryPath())
                }

                MenuDivider { visible: !backend.inTrash }

                MenuRow {
                    id: trashRow
                    label: backend.inTrash ? qsTr("Delete permanently") : qsTr("Move to Trash")
                    hint: "Del"
                    danger: backend.inTrash
                    enabled: backend.currentRow >= 0
                    onTriggered: backend.inTrash
                                 ? root.permanentDeleteRequested()
                                 : backend.trashSelection()
                }

                MenuRow {
                    id: emptyTrashRow
                    label: qsTr("Empty Trash")
                    danger: true
                    visible: backend.inTrash
                    onTriggered: root.emptyTrashRequested()
                }

                MenuDivider {}

                MenuRow {
                    id: hiddenRow
                    label: backend.showHidden ? qsTr("Hide hidden files") : qsTr("Show hidden files")
                    hint: "Ctrl+H"
                    visible: !backend.inTrash
                    onTriggered: backend.showHidden = !backend.showHidden
                }

                MenuRow {
                    id: propertiesRow
                    label: qsTr("Properties")
                    enabled: root.menuRow >= 0
                    onTriggered: root.propertiesRequested(root.currentEntryPath())
                }

                MenuRow {
                    id: refreshRow
                    label: qsTr("Refresh")
                    hint: "F5"
                    onTriggered: backend.refresh()
                }
            }

            Column {
                id: backgroundColumn
                visible: contextMenu.backgroundMenu
                anchors.fill: parent
                anchors.margins: 2

                MenuRow {
                    id: backgroundFolderRow
                    label: qsTr("New folder")
                    hint: "Ctrl+Shift+N"
                    positive: true
                    visible: !backend.inTrash
                    onTriggered: root.newFolderRequested()
                }

                MenuRow {
                    id: backgroundFileRow
                    label: qsTr("New file")
                    hint: "Ctrl+Shift+F"
                    positive: true
                    visible: !backend.inTrash
                    onTriggered: root.newFileRequested()
                }

                MenuRow {
                    id: backgroundTerminalRow
                    label: qsTr("Open terminal here")
                    visible: !backend.inTrash
                    onTriggered: backend.openTerminal(backend.path)
                }

                MenuRow {
                    id: backgroundWindowRow
                    label: qsTr("Open in new window")
                    visible: !backend.inTrash
                    onTriggered: backend.openInNewWindow(backend.path)
                }

                MenuDivider { visible: !backend.inTrash }

                MenuRow {
                    id: backgroundPasteRow
                    label: qsTr("Paste")
                    hint: "Ctrl+V"
                    visible: !backend.inTrash
                    enabled: backend.clipboardCount > 0
                    onTriggered: backend.pasteAsync()
                }

                MenuRow {
                    id: backgroundAddRow
                    label: qsTr("Add current folder")
                    visible: !backend.inTrash
                    enabled: !root.folderPinned
                    onTriggered: backend.addPlace(backend.path)
                }

                MenuDivider { visible: !backend.inTrash }

                MenuRow {
                    id: selectAllRow
                    label: qsTr("Select all")
                    hint: "Ctrl+A"
                    visible: !backend.inTrash
                    onTriggered: backend.selectAll()
                }

                MenuRow {
                    id: invertSelectionRow
                    label: qsTr("Invert selection")
                    visible: !backend.inTrash
                    enabled: backend.count > 0
                    onTriggered: backend.invertSelection()
                }

                MenuDivider { visible: !backend.inTrash }

                MenuRow {
                    id: sortNameRow
                    label: qsTr("Sort by name")
                           + (backend.sortField === "name"
                              ? (backend.sortAscending ? "  ▲" : "  ▼") : "")
                    onTriggered: backend.sortBy("name")
                }

                MenuRow {
                    id: sortSizeRow
                    label: qsTr("Sort by size")
                           + (backend.sortField === "size"
                              ? (backend.sortAscending ? "  ▲" : "  ▼") : "")
                    onTriggered: backend.sortBy("size")
                }

                MenuRow {
                    id: sortModifiedRow
                    label: qsTr("Sort by modified")
                           + (backend.sortField === "modified"
                              ? (backend.sortAscending ? "  ▲" : "  ▼") : "")
                    onTriggered: backend.sortBy("modified")
                }

                MenuRow {
                    id: sortTypeRow
                    label: qsTr("Sort by type")
                           + (backend.sortField === "type"
                              ? (backend.sortAscending ? "  ▲" : "  ▼") : "")
                    onTriggered: backend.sortBy("type")
                }

                MenuRow {
                    id: sortDirectionRow
                    label: backend.sortAscending ? qsTr("Descending") : qsTr("Ascending")
                    onTriggered: backend.setSortAscending(!backend.sortAscending)
                }

                MenuDivider { visible: !backend.inTrash }

                MenuRow {
                    id: backgroundPropertiesRow
                    label: qsTr("Properties")
                    onTriggered: root.propertiesRequested(backend.path)
                }

                MenuRow {
                    id: backgroundRestoreAllRow
                    label: qsTr("Restore all")
                    visible: backend.inTrash
                    enabled: backend.count > 0
                    onTriggered: {
                        backend.selectAll()
                        backend.restoreSelection()
                    }
                }

                MenuRow {
                    id: backgroundEmptyTrashRow
                    label: qsTr("Empty Trash")
                    danger: true
                    visible: backend.inTrash
                    onTriggered: root.emptyTrashRequested()
                }

                MenuDivider { visible: backend.inTrash }

                MenuRow {
                    id: backgroundRefreshRow
                    label: qsTr("Refresh")
                    hint: "F5"
                    onTriggered: backend.refresh()
                }
            }
        }
    }
}

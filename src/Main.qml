import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "drop.js" as Drop

ApplicationWindow {
    id: win
    width: 1200
    height: 780
    minimumWidth: 720
    minimumHeight: 520
    visible: true
    title: backend.path.length > 0 ? "prom — " + backend.displayPath : "prom"
    color: theme.background

    Material.theme: Material.Dark
    Material.accent: theme.accent
    Material.roundedScale: Material.NotRounded

    readonly property color accentColor: theme.accent
    readonly property color lineColor: theme.lighterBackground
    readonly property var current: backend.currentInfo
    property bool helpVisible: false
    property bool pathEditing: false
    // The details panel is off until asked for with the toolbar button or Ctrl+I.
    property bool infoVisible: false
    property bool typing: filterField.activeFocus || pathField.activeFocus
    property bool modalOpen: helpVisible || inputDialog.visible
                             || confirmDialog.visible || openWithDialog.visible
                             || propertiesDialog.visible || fileList.menuOpen
    property bool navEnabled: !modalOpen && !pathEditing
    // Qt matches shortcuts against Latin key names. With a Russian layout the
    // same physical key arrives as a Cyrillic letter, so a fallback maps the
    // physical key back to the shortcut that would have run.
    readonly property int scanBase: backend.platformName.indexOf("xcb") === 0 ? 8 : 0
    readonly property var scanKeys: ({
        16: "q", 17: "w", 18: "e", 19: "r", 20: "t", 21: "y", 22: "u",
        23: "i", 24: "o", 25: "p",
        30: "a", 31: "s", 32: "d", 33: "f", 34: "g", 35: "h",
        36: "j", 37: "k", 38: "l",
        44: "z", 45: "x", 46: "c", 47: "v", 48: "b", 49: "n", 50: "m"
    })
    // Some compositors and test tools deliver the Cyrillic text but no usable
    // scan code, so the letter itself is a second key to the same action.
    readonly property var textKeys: ({
        "й": "q", "ц": "w", "у": "e", "к": "r", "е": "t", "н": "y", "г": "u",
        "ш": "i", "щ": "o", "з": "p",
        "ф": "a", "ы": "s", "в": "d", "а": "f", "п": "g", "р": "h",
        "о": "j", "л": "k", "д": "l",
        "я": "z", "ч": "x", "с": "c", "м": "v", "и": "b", "т": "n", "ь": "m"
    })
    property string toastText: ""
    property bool toastError: false

    function moveUp() {
        backend.moveCurrent(backend.viewMode === "grid"
                            ? -Math.max(1, fileList.gridColumns) : -1)
    }

    function moveDown() {
        backend.moveCurrent(backend.viewMode === "grid"
                            ? Math.max(1, fileList.gridColumns) : 1)
    }

    function moveLeft() {
        if (backend.viewMode === "grid")
            backend.moveCurrent(-1)
        else
            backend.goUp()
    }

    function moveRight() {
        if (backend.viewMode === "grid")
            backend.moveCurrent(1)
        else
            backend.open(backend.currentRow)
    }

    function pageUp() {
        backend.moveCurrent(backend.viewMode === "grid"
                            ? -Math.max(1, fileList.gridColumns) * 4 : -12)
    }

    function pageDown() {
        backend.moveCurrent(backend.viewMode === "grid"
                            ? Math.max(1, fileList.gridColumns) * 4 : 12)
    }

    function startPathEdit() {
        if (win.modalOpen)
            return
        pathField.text = backend.displayPath
        win.pathEditing = true
        pathField.forceActiveFocus()
        pathField.selectAll()
    }

    function openRename() {
        if (backend.currentRow < 0)
            return
        inputDialog.present(qsTr("Rename"), qsTr("Name"), qsTr("Rename"),
                            win.current.name || "", true)
    }

    function openNewFolder() {
        inputDialog.present(qsTr("New folder"), qsTr("Name"), qsTr("Create"), "",
                            false, false, true)
    }

    function openNewFile() {
        inputDialog.present(qsTr("New file"), qsTr("Name"), qsTr("Create"),
                            backend.suggestedFileName(".txt"), false, true, true)
    }

    function openHelp() {
        win.helpVisible = true
        helpOverlay.open()
    }

    function openOpenWith() {
        if (backend.currentRow < 0 || win.current.isDir === true)
            return
        openWithDialog.present(win.current.name || "", win.current.path || "")
    }

    function openProperties(path) {
        if (path && path.length > 0)
            propertiesDialog.present(path)
    }

    function confirmPermanentDelete() {
        if (backend.currentRow < 0 && backend.selectedCount === 0)
            return
        const count = Math.max(1, backend.selectedCount)
        const message = count > 1
            ? qsTr("%n items will be deleted forever.", "", count)
            : qsTr("“%1” will be deleted forever.").arg(win.current.name || "")
        confirmDialog.ask(qsTr("Delete permanently?"), message,
                          qsTr("Delete"), "delete")
    }

    function confirmEmptyTrash() {
        confirmDialog.ask(qsTr("Empty Trash?"),
                          qsTr("Everything in the Trash will be deleted forever."),
                          qsTr("Empty Trash"), "empty")
    }

    // Runs only when no real Shortcut consumed the key, which is what happens
    // on a Russian layout.
    function handlePhysicalKey(event) {
        if (event.text === "?" && !win.typing && !win.modalOpen) {
            win.openHelp()
            return true
        }

        let key = win.scanKeys[event.nativeScanCode - win.scanBase]
        if (key === undefined) {
            const letter = (event.text || "").toLowerCase()
            if (letter.length === 1)
                key = win.textKeys[letter]
        }
        if (key === undefined)
            return false

        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0
        const alt = (event.modifiers & Qt.AltModifier) !== 0

        if (ctrl && !alt) {
            if (shift) {
                if (key === "n" && win.navEnabled && !win.typing && !backend.inTrash) {
                    win.openNewFolder()
                    return true
                }
                if (key === "f" && win.navEnabled && !win.typing && !backend.inTrash) {
                    win.openNewFile()
                    return true
                }
                if (key === "o" && win.navEnabled && !win.typing) {
                    win.openOpenWith()
                    return true
                }
                return false
            }
            switch (key) {
            case "l":
                if (!win.modalOpen) {
                    win.startPathEdit()
                    return true
                }
                return false
            case "f":
                if (!win.modalOpen) {
                    filterField.forceActiveFocus()
                    filterField.selectAll()
                    return true
                }
                return false
            case "h":
                if (win.navEnabled && !win.typing) {
                    backend.showHidden = !backend.showHidden
                    return true
                }
                return false
            case "i":
                if (win.navEnabled && !win.typing) {
                    win.infoVisible = !win.infoVisible
                    return true
                }
                return false
            case "r":
                if (win.navEnabled && !win.typing) {
                    backend.refresh()
                    return true
                }
                return false
            case "a":
                if (win.navEnabled && !win.typing) {
                    backend.selectAll()
                    return true
                }
                return false
            case "c":
                if (win.navEnabled && !win.typing && !backend.inTrash) {
                    backend.copySelection()
                    return true
                }
                return false
            case "x":
                if (win.navEnabled && !win.typing && !backend.inTrash) {
                    backend.cutSelection()
                    return true
                }
                return false
            case "v":
                if (win.navEnabled && !win.typing && !backend.inTrash) {
                    backend.pasteAsync()
                    return true
                }
                return false
            }
            return false
        }

        if (alt || shift)
            return false

        if (key === "k" && win.navEnabled && !win.typing) {
            win.moveUp()
            return true
        }
        if (key === "j" && win.navEnabled && !win.typing) {
            win.moveDown()
            return true
        }
        if (key === "q" && !win.typing && !win.modalOpen) {
            Qt.quit()
            return true
        }
        return false
    }

    function handleEscape() {
        if (win.pathEditing) {
            win.pathEditing = false
            fileList.forceFocus()
            return
        }
        if (backend.filter.length > 0) {
            backend.filter = ""
            fileList.forceFocus()
            return
        }
        if (filterField.activeFocus) {
            fileList.forceFocus()
            return
        }
        if (backend.selectedCount > 1) {
            backend.select(backend.currentRow)
            fileList.forceFocus()
        }
    }

    // Navigation is keyboard first; every shortcut is listed under ?.
    Shortcut { sequence: "Up"; enabled: win.navEnabled; onActivated: win.moveUp() }
    Shortcut { sequence: "Down"; enabled: win.navEnabled; onActivated: win.moveDown() }
    Shortcut { sequences: ["K", "Л"]; enabled: win.navEnabled && !win.typing; onActivated: win.moveUp() }
    Shortcut { sequences: ["J", "О"]; enabled: win.navEnabled && !win.typing; onActivated: win.moveDown() }
    Shortcut {
        sequence: "Home"
        enabled: win.navEnabled && !win.typing && backend.count > 0
        onActivated: backend.select(0)
    }
    Shortcut {
        sequence: "End"
        enabled: win.navEnabled && !win.typing && backend.count > 0
        onActivated: backend.select(backend.count - 1)
    }
    Shortcut { sequence: "PageUp"; enabled: win.navEnabled && !win.typing; onActivated: win.pageUp() }
    Shortcut { sequence: "PageDown"; enabled: win.navEnabled && !win.typing; onActivated: win.pageDown() }
    Shortcut {
        sequences: ["Return", "Enter"]
        enabled: win.navEnabled && !win.typing
        onActivated: backend.open(backend.currentRow)
    }
    Shortcut {
        sequence: "Space"
        enabled: win.navEnabled && !win.typing
        onActivated: backend.open(backend.currentRow)
    }
    Shortcut {
        sequence: "Backspace"
        enabled: win.navEnabled && !win.typing
        onActivated: backend.goUp()
    }
    Shortcut {
        sequence: "Left"
        enabled: win.navEnabled && !win.typing
        onActivated: win.moveLeft()
    }
    Shortcut {
        sequence: "Right"
        enabled: win.navEnabled && !win.typing
        onActivated: win.moveRight()
    }
    Shortcut {
        sequence: "Alt+Left"
        enabled: win.navEnabled && !win.typing
        onActivated: backend.goBack()
    }
    Shortcut {
        sequence: "Alt+Right"
        enabled: win.navEnabled && !win.typing
        onActivated: backend.goForward()
    }

    Shortcut { sequences: ["Ctrl+L", "Ctrl+Д"]; enabled: !win.modalOpen; onActivated: win.startPathEdit() }
    Shortcut {
        sequences: ["Ctrl+F", "Ctrl+А"]
        enabled: !win.modalOpen
        onActivated: {
            filterField.forceActiveFocus()
            filterField.selectAll()
        }
    }
    Shortcut {
        sequences: ["Ctrl+H", "Ctrl+Р"]
        enabled: !win.modalOpen && !win.typing
        onActivated: backend.showHidden = !backend.showHidden
    }
    Shortcut {
        sequences: ["Ctrl+I", "Ctrl+Ш"]
        enabled: !win.modalOpen && !win.typing
        onActivated: win.infoVisible = !win.infoVisible
    }
    Shortcut {
        sequence: "Ctrl+1"
        enabled: !win.modalOpen
        onActivated: backend.viewMode = "list"
    }
    Shortcut {
        sequence: "Ctrl+2"
        enabled: !win.modalOpen
        onActivated: backend.viewMode = "grid"
    }
    Shortcut {
        sequences: ["Ctrl+R", "Ctrl+К", "F5"]
        enabled: !win.modalOpen && !win.typing
        onActivated: backend.refresh()
    }
    Shortcut {
        sequences: ["Alt+Return", "Alt+Enter"]
        enabled: win.navEnabled && !win.typing
        onActivated: win.openProperties(backend.currentInfo.path || backend.path)
    }
    Shortcut {
        sequences: ["Ctrl+A", "Ctrl+Ф"]
        enabled: win.navEnabled && !win.typing
        onActivated: backend.selectAll()
    }
    Shortcut {
        sequences: ["Ctrl+C", "Ctrl+С"]
        enabled: win.navEnabled && !win.typing && !backend.inTrash
        onActivated: backend.copySelection()
    }
    Shortcut {
        sequences: ["Ctrl+X", "Ctrl+Ч"]
        enabled: win.navEnabled && !win.typing && !backend.inTrash
        onActivated: backend.cutSelection()
    }
    Shortcut {
        sequences: ["Ctrl+V", "Ctrl+М"]
        enabled: win.navEnabled && !win.typing && !backend.inTrash
        onActivated: backend.pasteAsync()
    }
    Shortcut {
        sequence: "F2"
        enabled: win.navEnabled && !win.typing && !backend.inTrash
        onActivated: win.openRename()
    }
    Shortcut {
        sequence: "Delete"
        enabled: win.navEnabled && !win.typing
        onActivated: backend.inTrash ? win.confirmPermanentDelete()
                                     : backend.trashSelection()
    }
    Shortcut {
        sequence: "Shift+Delete"
        enabled: win.navEnabled && !win.typing
        onActivated: win.confirmPermanentDelete()
    }
    Shortcut {
        sequences: ["Ctrl+Shift+N", "Ctrl+Shift+Т"]
        enabled: win.navEnabled && !win.typing && !backend.inTrash
        onActivated: win.openNewFolder()
    }
    Shortcut {
        sequences: ["Ctrl+Shift+F", "Ctrl+Shift+А"]
        enabled: win.navEnabled && !win.typing && !backend.inTrash
        onActivated: win.openNewFile()
    }
    Shortcut {
        sequences: ["Ctrl+Shift+O", "Ctrl+Shift+Щ"]
        enabled: win.navEnabled && !win.typing
        onActivated: win.openOpenWith()
    }
    Shortcut {
        sequence: "?"
        enabled: !win.typing && !win.modalOpen
        onActivated: win.openHelp()
    }
    Shortcut {
        sequences: ["Q", "Й"]
        enabled: !win.typing && !win.modalOpen
        onActivated: Qt.quit()
    }
    Shortcut {
        sequence: "Escape"
        enabled: !win.modalOpen || win.helpVisible
        onActivated: {
            if (win.helpVisible)
                helpOverlay.close()
            else
                win.handleEscape()
        }
    }

    component NavButton: Item {
        id: nav

        property string glyph: ""
        property string tip: ""
        signal clicked()

        implicitWidth: 30
        implicitHeight: 30
        opacity: enabled ? 1 : .3

        readonly property bool hot: navMouse.containsMouse && nav.enabled
        readonly property color faceColor: navMouse.pressed && nav.enabled
            ? Qt.darker(theme.selection, 1.25)
            : nav.hot ? theme.lighterBackground : theme.selection

        OrePlate {
            fill: nav.faceColor
            pressed: navMouse.pressed && nav.enabled
        }

        Text {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: 0
            anchors.verticalCenterOffset: 0
            text: nav.glyph
            color: nav.hot ? theme.brightForeground : theme.foreground
            font.pixelSize: 15
        }

        MouseArea {
            id: navMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: if (nav.enabled) nav.clicked()
        }

        ToolTip.visible: navMouse.containsMouse && nav.tip.length > 0
        ToolTip.text: nav.tip
        ToolTip.delay: 600
    }

    // Two small toggles for the file list: rows or tiles. Both keep the same
    // plate and the same pressed offset as the rest of the toolbar.
    component ViewButton: Item {
        id: viewButton

        property bool active: false
        property string mode: "list"
        property string tip: ""
        signal clicked()

        implicitWidth: 30
        implicitHeight: 30

        readonly property bool hot: viewMouse.containsMouse
        readonly property color ink: viewButton.active ? theme.accentForeground
                                                       : theme.foreground

        OrePlate {
            fill: viewButton.active ? theme.accent
                  : viewMouse.pressed ? Qt.darker(theme.selection, 1.25)
                  : viewButton.hot ? theme.lighterBackground
                  : theme.selection
            pressed: viewMouse.pressed
        }

        Column {
            visible: viewButton.mode === "list"
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: 0
            anchors.verticalCenterOffset: 0
            spacing: 3

            Repeater {
                model: 3

                Row {
                    spacing: 3

                    Rectangle {
                        width: 2
                        height: 2
                        color: viewButton.ink
                    }

                    Rectangle {
                        width: 9
                        height: 2
                        color: viewButton.ink
                    }
                }
            }
        }

        Grid {
            visible: viewButton.mode === "grid"
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: 0
            anchors.verticalCenterOffset: 0
            columns: 2
            spacing: 2

            Repeater {
                model: 4

                Rectangle {
                    width: 5
                    height: 5
                    color: viewButton.ink
                }
            }
        }

        MouseArea {
            id: viewMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: viewButton.clicked()
        }

        ToolTip.visible: viewMouse.containsMouse && viewButton.tip.length > 0
        ToolTip.text: viewButton.tip
        ToolTip.delay: 600
    }

    // The two extra mouse buttons navigate history like a browser. They are
    // handled in their own layer on top so it works over any part of the window,
    // and no other button or the wheel is touched.
    MouseArea {
        anchors.fill: parent
        z: 1000
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        enabled: !win.modalOpen && !win.pathEditing
        onPressed: (mouse) => {
            if (mouse.button === Qt.BackButton)
                backend.goBack()
            else if (mouse.button === Qt.ForwardButton)
                backend.goForward()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Keys.onPressed: (event) => {
            if (win.handlePhysicalKey(event))
                event.accepted = true
        }

        // ---- top bar -------------------------------------------------------
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 52
            color: theme.darkBackground

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 8

                Row {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 7

                    FileGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        kind: "logo"
                        size: 22
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: -2

                        Text {
                            text: "PROM"
                            color: theme.brightForeground
                            font.pixelSize: 15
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

                Row {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 6

                    NavButton {
                        glyph: "←"
                        tip: qsTr("Back")
                        enabled: backend.canGoBack
                        onClicked: backend.goBack()
                    }

                    NavButton {
                        glyph: "→"
                        tip: qsTr("Forward")
                        enabled: backend.canGoForward
                        onClicked: backend.goForward()
                    }

                    NavButton {
                        glyph: "↑"
                        tip: qsTr("Up")
                        enabled: backend.parentPath.length > 0
                        onClicked: backend.goUp()
                    }
                }

                OreFrame {
                    id: pathBar
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    Layout.alignment: Qt.AlignVCenter
                    fill: theme.darkerBackground
                    line: Qt.rgba(0, 0, 0, .70)
                    sunken: true

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.IBeamCursor
                        onClicked: win.startPathEdit()
                    }

                    Flickable {
                        id: crumbScroll
                        anchors.fill: parent
                        anchors.leftMargin: 7
                        anchors.rightMargin: 7
                        contentWidth: crumbsRow.width
                        contentHeight: height
                        clip: true
                        interactive: false
                        boundsBehavior: Flickable.StopAtBounds

                        Row {
                            id: crumbsRow
                            height: crumbScroll.height
                            spacing: 0

                            Repeater {
                                model: backend.breadcrumbs

                                delegate: Row {
                                    id: crumb
                                    height: crumbScroll.height
                                    spacing: 0

                                    Text {
                                        visible: index > 0
                                                 && backend.breadcrumbs[index - 1].label !== "/"
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "/"
                                        color: theme.muted
                                        font.pixelSize: 12
                                    }

                                    Item {
                                        width: crumbLabel.implicitWidth + 12
                                        height: crumb.height

                                        Item {
                                            anchors.fill: parent
                                            anchors.margins: 3
                                            visible: index === backend.breadcrumbs.length - 1
                                                     || crumbHover.hovered

                                            OrePlate {
                                                fill: index === backend.breadcrumbs.length - 1
                                                    ? theme.accent
                                                    : theme.selection
                                            }
                                        }

                                        Text {
                                            id: crumbLabel
                                            anchors.centerIn: parent
                                            anchors.horizontalCenterOffset: 0
                                            anchors.verticalCenterOffset: 0
                                            text: modelData.label
                                            color: index === backend.breadcrumbs.length - 1
                                                ? theme.accentForeground
                                                : crumbHover.hovered
                                                    ? theme.brightForeground : theme.foreground
                                            font.pixelSize: 12
                                        }

                                        HoverHandler { id: crumbHover }

                                        Rectangle {
                                            id: crumbDropHighlight
                                            anchors.fill: parent
                                            anchors.margins: 2
                                            visible: false
                                            color: "transparent"
                                            border.width: 1
                                            border.color: theme.accent
                                            z: 2
                                        }

                                        DropArea {
                                            anchors.fill: parent
                                            keys: ["text/uri-list"]
                                            onEntered: (drag) => {
                                                crumbDropHighlight.visible = true
                                                drag.accept()
                                            }
                                            onExited: crumbDropHighlight.visible = false
                                            onDropped: (drop) => {
                                                crumbDropHighlight.visible = false
                                                Drop.handle(backend, drop, modelData.path)
                                                drop.accept()
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: backend.goTo(modelData.path)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    TextField {
                        id: pathField
                        anchors.fill: parent
                        z: 10
                        visible: win.pathEditing
                        text: ""
                        color: theme.foreground
                        selectionColor: theme.accent
                        selectedTextColor: theme.accentForeground
                        font.pixelSize: 12
                        leftPadding: 7
                        rightPadding: 7
                        verticalAlignment: TextInput.AlignVCenter
                        selectByMouse: true
                        background: OreFrame {
                            fill: theme.darkerBackground
                            line: theme.accent
                            sunken: true
                        }
                        onAccepted: {
                            if (backend.goTo(pathField.text)) {
                                win.pathEditing = false
                                fileList.forceFocus()
                            }
                        }
                        onActiveFocusChanged: {
                            if (!activeFocus && win.pathEditing)
                                win.pathEditing = false
                        }
                    }
                }

                OreFrame {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: win.width >= 940 ? 190 : 140
                    Layout.preferredHeight: 30
                    fill: theme.darkerBackground
                    line: filterField.activeFocus ? theme.accent : Qt.rgba(0, 0, 0, .70)
                    sunken: true

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">"
                        color: filterField.activeFocus ? theme.accent : theme.muted
                        font.pixelSize: 12
                    }

                    TextField {
                        id: filterField
                        anchors.fill: parent
                        anchors.leftMargin: 19
                        anchors.rightMargin: filterField.text.length > 0 ? 23 : 6
                        placeholderText: ""
                        color: theme.foreground
                        placeholderTextColor: theme.muted
                        selectionColor: theme.accent
                        selectedTextColor: theme.accentForeground
                        font.pixelSize: 12
                        leftPadding: 0
                        rightPadding: 0
                        verticalAlignment: TextInput.AlignVCenter
                        background: Item {}
                        selectByMouse: true
                        onTextChanged: if (backend.filter !== text) backend.filter = text
                        onAccepted: backend.open(backend.currentRow)
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 19
                        anchors.verticalCenter: parent.verticalCenter
                        visible: filterField.text.length === 0
                        text: qsTr("Filter…")
                        color: theme.muted
                        font.pixelSize: 12
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        visible: filterField.text.length > 0
                        text: "×"
                        color: filterMouse.containsMouse ? theme.brightForeground : theme.muted
                        font.pixelSize: 15

                        MouseArea {
                            id: filterMouse
                            anchors.fill: parent
                            anchors.margins: -4
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                backend.filter = ""
                                fileList.forceFocus()
                            }
                        }
                    }
                }

                // Search toggle: a folder with a down arrow means "look in
                // subfolders too", and lights up while that mode is on.
                Item {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 30
                    implicitHeight: 30

                    OrePlate {
                        fill: backend.recursiveSearch ? theme.accent
                              : searchMouse.pressed ? Qt.darker(theme.selection, 1.25)
                              : searchMouse.containsMouse ? theme.lighterBackground
                              : theme.selection
                        pressed: searchMouse.pressed
                    }

                    Item {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 0
                        anchors.verticalCenterOffset: 0
                        width: 14
                        height: 13

                        Rectangle {
                            x: 0
                            y: 1
                            width: 6
                            height: 2
                            color: backend.recursiveSearch ? theme.accentForeground : theme.foreground
                        }

                        Rectangle {
                            x: 0
                            y: 3
                            width: 14
                            height: 9
                            color: "transparent"
                            border.width: 1
                            border.color: backend.recursiveSearch ? theme.accentForeground : theme.foreground
                        }

                        Rectangle {
                            x: 6
                            y: 5
                            width: 1
                            height: 4
                            color: backend.recursiveSearch ? theme.accentForeground : theme.muted
                        }

                        Rectangle {
                            x: 4
                            y: 8
                            width: 5
                            height: 1
                            color: backend.recursiveSearch ? theme.accentForeground : theme.muted
                        }

                        Rectangle {
                            x: 5
                            y: 9
                            width: 3
                            height: 1
                            color: backend.recursiveSearch ? theme.accentForeground : theme.muted
                        }
                    }

                    MouseArea {
                        id: searchMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            backend.recursiveSearch = !backend.recursiveSearch
                            filterField.forceActiveFocus()
                        }
                    }

                    ToolTip.visible: searchMouse.containsMouse
                    ToolTip.text: qsTr("Search subfolders")
                    ToolTip.delay: 600
                }

                ViewButton {
                    Layout.alignment: Qt.AlignVCenter
                    mode: "list"
                    active: backend.viewMode === "list"
                    tip: qsTr("List view") + "  Ctrl+1"
                    onClicked: backend.viewMode = "list"
                }

                ViewButton {
                    Layout.alignment: Qt.AlignVCenter
                    mode: "grid"
                    active: backend.viewMode === "grid"
                    tip: qsTr("Tile view") + "  Ctrl+2"
                    onClicked: backend.viewMode = "grid"
                }

                // Details toggle: two panes drawn from pixels, not an icon font.
                Item {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 30
                    implicitHeight: 30

                    OrePlate {
                        fill: win.infoVisible ? theme.blue
                              : infoMouse.pressed ? Qt.darker(theme.selection, 1.25)
                              : infoMouse.containsMouse ? theme.lighterBackground
                              : theme.selection
                        pressed: infoMouse.pressed
                    }

                    Item {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 0
                        anchors.verticalCenterOffset: 0
                        width: 14
                        height: 12

                        Rectangle {
                            anchors.fill: parent
                            color: "transparent"
                            border.width: 1
                            border.color: win.infoVisible ? theme.background : theme.blue
                        }

                        Rectangle {
                            x: 4
                            y: 1
                            width: 1
                            height: 10
                            color: win.infoVisible ? theme.background : theme.blue
                        }

                        Rectangle {
                            x: 7
                            y: 3
                            width: 5
                            height: 1
                            color: win.infoVisible ? theme.background : theme.blue
                            opacity: win.infoVisible ? 1 : .65
                        }

                        Rectangle {
                            x: 7
                            y: 6
                            width: 5
                            height: 1
                            color: win.infoVisible ? theme.background : theme.blue
                            opacity: win.infoVisible ? 1 : .65
                        }

                        Rectangle {
                            x: 7
                            y: 9
                            width: 3
                            height: 1
                            color: win.infoVisible ? theme.background : theme.blue
                            opacity: win.infoVisible ? 1 : .65
                        }
                    }

                    MouseArea {
                        id: infoMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.infoVisible = !win.infoVisible
                    }

                    ToolTip.visible: infoMouse.containsMouse
                    ToolTip.text: qsTr("Details")
                    ToolTip.delay: 600
                }

                Item {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 30
                    implicitHeight: 30

                    OrePlate {
                        fill: helpMouse.pressed ? Qt.darker(theme.blue, 1.25)
                              : helpMouse.containsMouse ? Qt.lighter(theme.blue, 1.08)
                              : theme.blue
                        pressed: helpMouse.pressed
                    }

                    Text {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 0
                        anchors.verticalCenterOffset: 0
                        text: "?"
                        color: theme.background
                        font.pixelSize: 14
                        font.weight: Font.Bold
                    }

                    MouseArea {
                        id: helpMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.openHelp()
                    }

                    ToolTip.visible: helpMouse.containsMouse
                    ToolTip.text: qsTr("Help")
                    ToolTip.delay: 600
                }
            }
        }

        // ---- body ----------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Sidebar {
                Layout.preferredWidth: win.width >= 1000 ? 208 : 190
                Layout.fillHeight: true
                onEmptyTrashRequested: win.confirmEmptyTrash()
                onMenuClosed: fileList.forceFocus()
            }

            FileList {
                id: fileList
                Layout.fillWidth: true
                Layout.fillHeight: true
                onRenameRequested: win.openRename()
                onNewFolderRequested: win.openNewFolder()
                onNewFileRequested: win.openNewFile()
                onOpenWithRequested: win.openOpenWith()
                onPermanentDeleteRequested: win.confirmPermanentDelete()
                onEmptyTrashRequested: win.confirmEmptyTrash()
                onPropertiesRequested: function(path) { win.openProperties(path) }
            }

            InfoPanel {
                Layout.preferredWidth: win.width >= 1200 ? 300 : 284
                Layout.fillHeight: true
                visible: win.infoVisible
            }
        }

        // ---- operation progress ---------------------------------------------
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: backend.operationRunning ? 38 : 0
            visible: backend.operationRunning
            color: theme.darkBackground
            clip: true

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 1
                color: theme.selection
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 13
                anchors.rightMargin: 12
                spacing: 14

                Text {
                    Layout.maximumWidth: parent.width * 0.55
                    text: backend.operationText
                    color: theme.foreground
                    font.pixelSize: 10
                    elide: Text.ElideMiddle
                }

                Item {
                    Layout.fillWidth: true
                    height: 4

                    Rectangle {
                        anchors.fill: parent
                        color: theme.selection
                    }

                    Rectangle {
                        width: backend.operationProgress < 0
                               ? parent.width * 0.30
                               : parent.width * Math.max(0, backend.operationProgress) / 100
                        height: parent.height
                        color: theme.accent
                        opacity: backend.operationProgress < 0 ? 0.55 : 1
                    }
                }

                ActionButton {
                    implicitWidth: 84
                    implicitHeight: 24
                    text: qsTr("Cancel")
                    onClicked: backend.cancelOperation()
                }
            }
        }

        // ---- status bar ----------------------------------------------------
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            color: theme.darkerBackground

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 3
                color: theme.accent
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 13
                anchors.rightMargin: 12
                spacing: 8

                Text {
                    text: backend.statusText
                    color: theme.foreground
                    font.pixelSize: 10
                    font.letterSpacing: .5
                }

                Text {
                    visible: backend.selectionText.length > 0
                    text: backend.selectionText
                    color: theme.accent
                    font.pixelSize: 10
                    font.letterSpacing: .5
                }

                Item { Layout.fillWidth: true }

                Item {
                    visible: backend.clipboardCount > 0
                    height: 18
                    width: clipboardLabel.implicitWidth + 12

                    OrePlate {
                        fill: theme.accent
                    }

                    Text {
                        id: clipboardLabel
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 0
                        anchors.verticalCenterOffset: 0
                        text: backend.clipboardText
                        color: theme.accentForeground
                        font.pixelSize: 9
                        font.letterSpacing: .8
                        font.weight: Font.Bold
                    }
                }

                Text {
                    text: backend.freeSpaceText
                    color: theme.muted
                    font.pixelSize: 10
                    font.letterSpacing: .5
                }

                Item {
                    implicitWidth: helpHint.implicitWidth + 4
                    implicitHeight: 18

                    Text {
                        id: helpHint
                        anchors.centerIn: parent
                        text: "? " + qsTr("Help")
                        color: statusHelpMouse.containsMouse ? Qt.lighter(theme.blue, 1.25)
                                                             : theme.blue
                        font.pixelSize: 10
                        font.letterSpacing: .5
                    }

                    MouseArea {
                        id: statusHelpMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.openHelp()
                    }
                }
            }
        }
    }

    // ---- toast -------------------------------------------------------------
    Item {
        id: toast
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: backend.operationRunning ? 82 : 44
        width: Math.min(540, win.width - 120)
        height: 32
        opacity: win.toastText.length > 0 ? 1 : 0
        z: 50

        OrePlate {
            fill: win.toastError ? theme.danger : theme.accent
        }

        Behavior on opacity { NumberAnimation { duration: 120 } }

        Text {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.topMargin: 5
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            text: win.toastText
            color: theme.background
            font.pixelSize: 11
            font.letterSpacing: .5
            font.weight: Font.Bold
            elide: Text.ElideRight
        }
    }

    Timer {
        id: toastTimer
        interval: 2800
        onTriggered: win.toastText = ""
    }

    Connections {
        target: backend
        function onMessage(text, error) {
            win.toastText = text
            win.toastError = error
            toastTimer.restart()
        }
        function onFilterChanged() {
            if (filterField.text !== backend.filter)
                filterField.text = backend.filter
        }
        function onPathChanged() {
            Qt.callLater(function() {
                if (crumbScroll.contentWidth > crumbScroll.width)
                    crumbScroll.contentX = crumbScroll.contentWidth - crumbScroll.width
            })
        }
    }

    InputDialog {
        id: inputDialog
        onSubmitted: function(value) {
            const error = inputDialog.renameMode
                ? backend.renameCurrent(value)
                : inputDialog.fileMode
                    ? backend.createFile(value)
                    : backend.createFolder(value)
            if (error.length > 0)
                inputDialog.error = error
            else
                inputDialog.close()
        }
        onClosed: fileList.forceFocus()
    }

    ConfirmDialog {
        id: confirmDialog
        onConfirmed: {
            if (confirmDialog.action === "empty")
                backend.emptyTrash()
            else if (backend.inTrash)
                backend.deletePermanently()
            else
                backend.deleteSelectionPermanently()
            confirmDialog.close()
        }
        onClosed: fileList.forceFocus()
    }

    PropertiesDialog {
        id: propertiesDialog
        onClosed: fileList.forceFocus()
    }

    OpenWithDialog {
        id: openWithDialog
        onChosen: function(desktopFile, always) {
            if (always)
                backend.setDefaultApp(openWithDialog.filePath, desktopFile)
            backend.openWith(openWithDialog.filePath, desktopFile)
        }
        onClosed: fileList.forceFocus()
    }

    Connections {
        target: backend
        function onOpenWithRequested(path) {
            const name = path.substring(path.lastIndexOf("/") + 1)
            openWithDialog.present(name, path)
        }
        function onShowPropertiesRequested(path) {
            win.openProperties(path)
        }
    }

    HelpOverlay {
        id: helpOverlay
        onClosed: {
            win.helpVisible = false
            fileList.forceFocus()
        }
    }

    Component.onCompleted: fileList.forceFocus()
}

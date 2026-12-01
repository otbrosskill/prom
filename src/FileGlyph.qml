import QtQuick
import "PixelPatterns.js" as Pixel

// A 16x16 pixel glyph drawn from PixelPatterns.js. Folders use the theme
// accent, files take a tint from their kind, and places ask for a named
// pattern such as "home" or "disk". Drawing the grid keeps every icon crisp.
Item {
    id: root

    property bool isDir: false
    property string suffix: ""
    property bool isLink: false
    property string kind: ""
    property bool inverted: false
    property real size: 20
    property string thumbnailSource: ""

    implicitWidth: size
    implicitHeight: size
    clip: thumbnailSource.length > 0

    readonly property bool showsThumbnail: thumbnailSource.length > 0
                                            && !isDir && !isLink && patternName === "image"

    readonly property string patternName: {
        if (kind.length > 0)
            return kind
        if (isDir)
            return "folder"
        switch (suffix) {
        case "png": case "jpg": case "jpeg": case "gif": case "webp": case "svg":
        case "bmp": case "avif": case "heic": case "tiff": case "ico":
            return "image"
        case "mp4": case "mkv": case "mov": case "avi": case "webm": case "m4v": case "ogv":
            return "video"
        case "mp3": case "flac": case "ogg": case "wav": case "m4a": case "opus": case "aac":
            return "audio"
        case "zip": case "tar": case "gz": case "xz": case "7z": case "rar": case "zst": case "bz2":
            return "archive"
        case "c": case "cc": case "cpp": case "h": case "hpp": case "py": case "js": case "ts":
        case "rs": case "go": case "java": case "sh": case "qml": case "json": case "toml":
        case "yaml": case "yml": case "xml": case "html": case "css": case "scss": case "md":
            return "code"
        case "pdf": case "doc": case "docx": case "odt": case "txt": case "rtf":
            return "pdf"
        case "exe": case "bin": case "appimage": case "run": case "desktop":
            return "exec"
        default:
            return "file"
        }
    }

    readonly property color baseTint: {
        switch (kind) {
        case "home": case "logo": case "folder": return theme.accent
        case "documents": return theme.blue
        case "downloads": return theme.green
        case "pictures": return theme.magenta
        case "music": return theme.orange
        case "videos": return theme.cyan
        case "trash": return theme.danger
        case "root": return theme.foreground
        case "disk": return theme.yellow
        }
        if (isDir)
            return theme.accent
        switch (patternName) {
        case "image": return theme.green
        case "video": return theme.magenta
        case "audio": return theme.orange
        case "archive": return theme.yellow
        case "code": return theme.cyan
        case "pdf": return theme.blue
        case "exec": return theme.green
        default: return theme.muted
        }
    }

    readonly property color tint: inverted ? theme.accentForeground : baseTint
    readonly property color detail: inverted ? theme.accentForeground : theme.brightForeground
    readonly property color secondary: inverted ? theme.accentForeground : theme.accent
    readonly property string repaintKey: patternName + "|" + tint + "|" + size + "|" + inverted + "|" + isLink

    onRepaintKeyChanged: canvas.requestPaint()

    Rectangle {
        anchors.fill: parent
        visible: root.showsThumbnail
        color: theme.darkerBackground
    }

    Image {
        anchors.fill: parent
        visible: root.showsThumbnail && status === Image.Ready
        source: root.showsThumbnail ? root.thumbnailSource : ""
        sourceSize.width: Math.max(16, Math.round(root.size * 2))
        sourceSize.height: Math.max(16, Math.round(root.size * 2))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        visible: !root.showsThumbnail
        renderStrategy: Canvas.Cooperative

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()

        Connections {
            target: theme
            function onChanged() { canvas.requestPaint() }
        }

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const rows = Pixel.get(root.patternName)
            const step = width / 16
            const body = Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.30)

            for (let y = 0; y < 16; ++y) {
                const row = rows[y]
                for (let x = 0; x < 16; ++x) {
                    const cell = row.charAt(x)
                    if (cell === ".")
                        continue
                    ctx.fillStyle = cell === "#" ? root.tint
                                   : cell === "+" ? body
                                   : cell === "=" ? root.detail
                                   : root.secondary
                    const x0 = Math.round(x * step)
                    const x1 = Math.round((x + 1) * step)
                    const y0 = Math.round(y * step)
                    const y1 = Math.round((y + 1) * step)
                    ctx.fillRect(x0, y0, x1 - x0, y1 - y0)
                }
            }

            if (root.isLink) {
                const dot = Math.max(1, Math.round(step))
                ctx.fillStyle = root.tint
                ctx.fillRect(width - dot * 3, 0, dot * 3, dot)
                ctx.fillRect(width - dot, dot, dot, dot)
                ctx.fillRect(width - dot * 2, dot * 2, dot * 2, dot)
            }
        }
    }
}

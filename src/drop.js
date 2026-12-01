.pragma library

// Internal drags carry the rows that started them, external drags only carry
// URLs. Both end up as a plain list of paths.
function paths(drop) {
    const source = drop.source
    if (source !== null && source !== undefined && source.dragPaths !== undefined)
        return source.dragPaths
    return drop.urls
}

// Dragging inside prom moves by default; holding Ctrl copies, matching the
// file managers people already use.
function handle(backend, drop, targetPath) {
    const list = paths(drop)
    if (!list || list.length === 0)
        return

    const internal = drop.source !== null && drop.source !== undefined
        && drop.source.dragPaths !== undefined
    const move = internal ? drop.action !== Qt.CopyAction
                          : drop.action === Qt.MoveAction
    backend.dropPathsAsync(list, targetPath, move)
}

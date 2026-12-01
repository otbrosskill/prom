#include "backend.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QDirIterator>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QMimeData>
#include <QMimeDatabase>
#include <QMimeType>
#include <QPointer>
#include <QProcess>
#include <QRunnable>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QThreadPool>
#include <QUrl>
#include <algorithm>
#include <functional>

namespace {
constexpr qint64 previewLimit = 512 * 1024;
constexpr int previewBytes = 6000;
constexpr int searchLimit = 8000;

// QThreadPool takes a runnable on every Qt 6 release, unlike the newer
// std::function overload, so a tiny wrapper keeps prom building everywhere.
class SearchTask : public QRunnable {
public:
    explicit SearchTask(std::function<void()> run) : m_run(std::move(run)) { setAutoDelete(true); }
    void run() override { m_run(); }

private:
    std::function<void()> m_run;
};

// Tests point this at a temporary folder, so they never touch the real
// sidebar configuration.
QSettings promSettings()
{
    const QString dir = qEnvironmentVariable("PROM_SETTINGS_DIR");
    if (!dir.isEmpty())
        return QSettings(dir + "/prom.ini", QSettings::IniFormat);
    return QSettings(QSettings::IniFormat, QSettings::UserScope, "prom", "prom");
}

QString previewFor(const QString &path)
{
    const QFileInfo info(path);
    if (!info.isFile() || info.size() <= 0 || info.size() > previewLimit)
        return {};
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    QByteArray data = file.read(previewBytes);
    // A zero byte almost always means binary; showing mojibake helps nobody.
    if (data.contains('\0'))
        return {};
    QString text = QString::fromUtf8(data);
    if (data.size() == previewBytes)
        text += QStringLiteral("\n…");
    return text;
}

QString formatSize(qint64 bytes)
{
    if (bytes < 1024)
        return Backend::tr("%n bytes", "", int(qMin<qint64>(bytes, 1000000000)));
    return QLocale().formattedDataSize(bytes, 1, QLocale::DataSizeTraditionalFormat);
}

// The byte count drives the transfer progress bar. Symlinks are skipped so a
// loop of links can never turn the count into an endless walk.
qint64 treeSize(const QString &path, const std::atomic_bool *cancel)
{
    if (cancel && *cancel)
        return 0;
    const QFileInfo info(path);
    if (info.isSymLink())
        return 0;
    if (info.isFile())
        return info.size();
    if (!info.isDir())
        return 0;
    qint64 total = 0;
    QDirIterator it(path, QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System,
                    QDirIterator::Subdirectories);
    while (it.hasNext()) {
        if (cancel && *cancel)
            return 0;
        it.next();
        const QFileInfo child = it.fileInfo();
        if (!child.isSymLink() && child.isFile())
            total += child.size();
    }
    return total;
}

bool isImage(const QString &path)
{
    static QMimeDatabase database;
    return database.mimeTypeForFile(path, QMimeDatabase::MatchExtension).name().startsWith("image/");
}

// The [Desktop Entry] group of a .desktop file as plain key/value pairs. Only
// the keys prom needs are looked at; everything else is left alone.
QHash<QString, QString> readDesktopEntry(const QString &path)
{
    QHash<QString, QString> values;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return values;

    bool inEntry = false;
    while (!file.atEnd()) {
        const QString line = QString::fromUtf8(file.readLine()).trimmed();
        if (line.isEmpty() || line.startsWith('#'))
            continue;
        if (line.startsWith('[')) {
            inEntry = line == "[Desktop Entry]";
            continue;
        }
        if (!inEntry)
            continue;
        const int equals = line.indexOf('=');
        if (equals <= 0)
            continue;
        values.insert(line.left(equals).trimmed(), line.mid(equals + 1).trimmed());
    }
    return values;
}

QString localizedDesktopName(const QHash<QString, QString> &values)
{
    const QString locale = QLocale::system().name();
    const QString language = locale.section('_', 0, 0);
    for (const QString &key : {QStringLiteral("Name[%1]").arg(locale),
                               QStringLiteral("Name[%1]").arg(language)}) {
        const auto it = values.constFind(key);
        if (it != values.constEnd() && !it->isEmpty())
            return *it;
    }
    return values.value("Name");
}

// The desktop id from mimeapps.list, e.g. org.gnome.Loupe.desktop. Prom reads
// the files itself because Qt has no API for the default application. When no
// explicit default is set, the first entry of mimeinfo.cache is what gio and
// the desktop use, so prom follows the same order.
QString defaultDesktopId(const QString &mimeName)
{
    const QStringList dataDirs = QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation);
    const auto installed = [&dataDirs](const QString &id) {
        for (const QString &dir : dataDirs)
            if (QFileInfo::exists(dir + "/applications/" + id))
                return true;
        return false;
    };

    const auto association = [&mimeName](const QString &path, const QString &sectionName) {
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly))
            return QString();
        bool inSection = false;
        while (!file.atEnd()) {
            const QString line = QString::fromUtf8(file.readLine()).trimmed();
            if (line.isEmpty() || line.startsWith('#'))
                continue;
            if (line.startsWith('[')) {
                inSection = line == sectionName;
                continue;
            }
            if (!inSection)
                continue;
            const int equals = line.indexOf('=');
            if (equals <= 0 || line.left(equals).trimmed() != mimeName)
                continue;
            for (const QString &id : line.mid(equals + 1).split(';', Qt::SkipEmptyParts)) {
                if (!id.trimmed().isEmpty())
                    return id.trimmed();
            }
        }
        return QString();
    };

    QStringList mimeapps;
    const QString userConfig = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (!userConfig.isEmpty())
        mimeapps.append(userConfig + "/mimeapps.list");
    for (const QString &dir : QStandardPaths::standardLocations(QStandardPaths::GenericConfigLocation))
        mimeapps.append(dir + "/mimeapps.list");

    for (const QString &dir : dataDirs)
        mimeapps.append(dir + "/applications/mimeapps.list");
    mimeapps.removeDuplicates();

    for (const QString &path : mimeapps) {
        const QString id = association(path, "[Default Applications]");
        if (!id.isEmpty() && installed(id))
            return id;
    }
    for (const QString &dir : dataDirs) {
        const QString id = association(dir + "/applications/mimeinfo.cache", "[MIME Cache]");
        if (!id.isEmpty() && installed(id))
            return id;
    }
    return {};
}

// The installed .desktop file behind a desktop id such as
// "org.gnome.Nautilus.desktop".
QString desktopFileForId(const QString &id)
{
    if (id.isEmpty())
        return {};
    const QStringList dataDirs = QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation);
    for (const QString &dir : dataDirs) {
        const QString path = dir + "/applications/" + id;
        if (QFileInfo::exists(path))
            return path;
    }
    return {};
}

// Whether the program named in an Exec line is actually installed. Desktop
// entries often survive an uninstall and would otherwise be dead menu rows.
bool desktopExecExists(const QString &exec)
{
    const QStringList tokens = QProcess::splitCommand(exec);
    if (tokens.isEmpty())
        return false;
    const QString program = tokens.first();
    if (program.contains('/'))
        return QFileInfo(program).isExecutable();
    return !QStandardPaths::findExecutable(program).isEmpty();
}

// Launch a desktop entry with one local file, the way a desktop shell would.
// Returns false when the entry has no usable program, so the caller can offer
// the Open With picker instead of failing silently.
bool launchDesktopEntry(const QString &desktopFile, const QString &path)
{
    const QHash<QString, QString> values = readDesktopEntry(desktopFile);
    if (values.value("Type", "Application") != "Application")
        return false;

    QStringList tokens = QProcess::splitCommand(values.value("Exec"));
    if (tokens.isEmpty())
        return false;

    QString program = tokens.takeFirst();
    if (program.isEmpty())
        return false;
    if (program.contains('/')) {
        if (!QFileInfo(program).isExecutable())
            return false;
    } else if (QStandardPaths::findExecutable(program).isEmpty()) {
        return false;
    }

    static const QString percent = QStringLiteral("\x01");
    QStringList arguments;
    for (QString token : tokens) {
        const bool wholeIcon = token == "%i";
        token.replace("%%", percent);
        token.replace("%f", path);
        token.replace("%F", path);
        token.replace("%u", path);
        token.replace("%U", path);
        token.replace("%c", QString());
        token.replace("%k", QString());
        token.replace("%i", QString());
        token.replace(percent, "%");
        if (wholeIcon) {
            if (!arguments.isEmpty()
                && (arguments.last() == "--icon" || arguments.last() == "-i"))
                arguments.removeLast();
            continue;
        }
        if (!token.isEmpty())
            arguments.append(token);
    }
    if (!values.value("Exec").contains("%f", Qt::CaseInsensitive)
        && !values.value("Exec").contains("%u", Qt::CaseInsensitive))
        arguments.append(path);

    return QProcess::startDetached(program, arguments, values.value("Path"));
}


QString trashOriginalPath(const QString &infoFile)
{
    QFile file(infoFile);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text))
        return {};
    while (!file.atEnd()) {
        const QByteArray line = file.readLine().trimmed();
        if (line.startsWith("Path="))
            return QUrl::fromPercentEncoding(line.mid(5));
    }
    return {};
}

QString permissionsText(QFileDevice::Permissions permissions)
{
    QString text;
    const auto bit = [&text, permissions](QFileDevice::Permission permission, char value) {
        text += permissions.testFlag(permission) ? QLatin1Char(value) : QLatin1Char('-');
    };
    bit(QFileDevice::ReadOwner, 'r');
    bit(QFileDevice::WriteOwner, 'w');
    bit(QFileDevice::ExeOwner, 'x');
    bit(QFileDevice::ReadGroup, 'r');
    bit(QFileDevice::WriteGroup, 'w');
    bit(QFileDevice::ExeGroup, 'x');
    bit(QFileDevice::ReadOther, 'r');
    bit(QFileDevice::WriteOther, 'w');
    bit(QFileDevice::ExeOther, 'x');
    return text;
}
} // namespace

Backend::Backend(const QString &startPath, QObject *parent)
    : QAbstractListModel(parent)
{
    m_collator.setNumericMode(true);
    m_collator.setCaseSensitivity(Qt::CaseInsensitive);
    m_collator.setLocale(QLocale());

    m_watchDebounce.setSingleShot(true);
    m_watchDebounce.setInterval(160);
    connect(&m_watchDebounce, &QTimer::timeout, this, &Backend::reload);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_watchDebounce.start(); });

    // Typing in the filter should not start one scan per key press.
    m_searchTimer.setSingleShot(true);
    m_searchTimer.setInterval(220);
    connect(&m_searchTimer, &QTimer::timeout, this, &Backend::startSearch);

    const QSettings settings = promSettings();
    m_hiddenPlaces = settings.value("sidebar/hidden").toStringList();
    m_customPlaces = settings.value("sidebar/custom").toStringList();
    m_viewMode = settings.value("viewMode", "list").toString();
    if (m_viewMode != "grid")
        m_viewMode = "list";

    // Disks are mounted and unmounted outside prom, so the list has to notice
    // that by itself instead of only at startup.
    m_volumeTimer.setInterval(5000);
    connect(&m_volumeTimer, &QTimer::timeout, this, &Backend::refreshVolumes);
    m_volumeTimer.start();

    QString start = startPath.trimmed();
    if (start.isEmpty())
        start = QDir::homePath();
    if (start == "~")
        start = QDir::homePath();
    else if (start.startsWith("~/"))
        start = QDir::homePath() + start.mid(1);

    QFileInfo info(start);
    if (!info.exists())
        start = QDir::homePath();
    info = QFileInfo(start);
    if (info.isFile()) {
        m_pendingSelection = info.absoluteFilePath();
        start = info.absolutePath();
    }

    m_path = QDir(start).canonicalPath();
    if (m_path.isEmpty())
        m_path = QDir::homePath();

    updateCrumbs();
    reload();
    refreshPlaces();
}

Backend::~Backend()
{
    if (m_cancelFlag)
        *m_cancelFlag = true;
}

int Backend::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_entries.size();
}

QVariant Backend::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_entries.size())
        return {};
    const Entry &entry = m_entries.at(index.row());
    switch (role) {
    case NameRole: return entry.name;
    case PathRole: return entry.path;
    case RelativeRole: return entry.relative;
    case IsDirRole: return entry.isDir;
    case IsLinkRole: return entry.isLink;
    case HiddenRole: return entry.hidden;
    case SuffixRole: return entry.suffix;
    case SizeTextRole: return entry.isDir ? QString() : formatSize(entry.size);
    case ModifiedTextRole:
        return entry.modified.isValid() ? QLocale().toString(entry.modified, QLocale::ShortFormat) : QString();
    case SelectedRole: return m_selectedPaths.contains(entry.path);
    default: return {};
    }
}

QHash<int, QByteArray> Backend::roleNames() const
{
    return {
        {NameRole, "name"},
        {PathRole, "path"},
        {RelativeRole, "relative"},
        {IsDirRole, "isDir"},
        {IsLinkRole, "isLink"},
        {HiddenRole, "hidden"},
        {SuffixRole, "suffix"},
        {SizeTextRole, "sizeText"},
        {ModifiedTextRole, "modifiedText"},
        {SelectedRole, "selected"},
    };
}

QString Backend::displayPath() const
{
    const QString home = QDir::homePath();
    if (m_path == home)
        return "~";
    if (m_path.startsWith(home + "/"))
        return "~" + m_path.mid(home.size());
    return m_path;
}

QString Backend::parentPath() const
{
    const QString parent = QFileInfo(m_path).absolutePath();
    return parent == m_path ? QString() : parent;
}

int Backend::currentRow() const
{
    for (int row = 0; row < m_entries.size(); ++row)
        if (m_entries.at(row).path == m_currentPath)
            return row;
    return -1;
}

void Backend::setShowHidden(bool show)
{
    if (show == m_showHidden)
        return;
    m_showHidden = show;
    emit showHiddenChanged();
    refreshFilter();
}

void Backend::setFilterText(const QString &text)
{
    if (text == m_filter)
        return;
    m_filter = text;
    emit filterChanged();
    refreshFilter();
}

void Backend::setRecursiveSearch(bool on)
{
    if (on == m_recursiveSearch)
        return;
    m_recursiveSearch = on;
    emit recursiveSearchChanged();
    if (on && !m_filter.trimmed().isEmpty())
        m_searchTimer.start();
    else
        reload();
}

void Backend::setViewMode(const QString &mode)
{
    const QString normalized = mode == "grid" ? "grid" : "list";
    if (normalized == m_viewMode)
        return;
    m_viewMode = normalized;
    QSettings settings = promSettings();
    settings.setValue("viewMode", m_viewMode);
    emit viewModeChanged();
}

// In search mode the visible list comes from the scanner, not from the folder
// listing, so changes to the filter or to hidden files schedule a new scan.
void Backend::refreshFilter()
{
    if (m_recursiveSearch && !m_filter.trimmed().isEmpty()) {
        m_searchTimer.start();
        return;
    }
    if (m_recursiveSearch) {
        // Clearing the query leaves search mode's result list behind.
        reload();
        return;
    }
    applyFilter();
}

QString Backend::statusText() const
{
    if (m_recursiveSearch && !m_filter.trimmed().isEmpty())
        return tr("%n found", "", m_entries.size());
    if (!m_filter.trimmed().isEmpty()) {
        int total = 0;
        for (const auto &entry : m_all)
            if (!entry.hidden || m_showHidden)
                ++total;
        return tr("%1 of %2").arg(m_entries.size()).arg(total);
    }
    return tr("%n items", "", m_entries.size());
}

QString Backend::selectionText() const
{
    if (m_selectedPaths.size() < 2)
        return {};
    qint64 size = 0;
    for (const auto &entry : m_entries)
        if (m_selectedPaths.contains(entry.path))
            size += entry.size;
    const QString label = tr("%n selected", "", m_selectedPaths.size());
    return size > 0 ? label + " · " + formatSize(size) : label;
}

QString Backend::clipboardText() const
{
    if (m_clipboard.isEmpty())
        return {};
    const int count = m_clipboard.size();
    return m_cut ? tr("%n cut", "", count) : tr("%n copied", "", count);
}

QString Backend::freeSpaceText() const
{
    const QStorageInfo storage(m_path);
    if (!storage.isValid() || !storage.isReady())
        return {};
    return tr("%1 free").arg(formatSize(storage.bytesAvailable()));
}

void Backend::setPath(const QString &path)
{
    const bool hadFilter = !m_filter.isEmpty();
    m_path = path;
    m_filter.clear();
    m_selectedPaths.clear();
    m_currentPath.clear();
    m_restoreRow = -1;
    updateCrumbs();
    emit pathChanged();
    if (hadFilter)
        emit filterChanged();
    reload();
    refreshPlaces();
}

bool Backend::goTo(const QString &path)
{
    QString expanded = path.trimmed();
    if (expanded.isEmpty())
        return false;
    if (expanded == "~")
        expanded = QDir::homePath();
    else if (expanded.startsWith("~/"))
        expanded = QDir::homePath() + expanded.mid(1);

    QFileInfo info(expanded);
    if (!info.exists()) {
        emit message(tr("Cannot open %1").arg(path), true);
        return false;
    }
    if (info.isFile()) {
        m_pendingSelection = info.absoluteFilePath();
        expanded = info.absolutePath();
        info = QFileInfo(expanded);
    }
    if (!info.isDir()) {
        emit message(tr("Cannot open %1").arg(path), true);
        return false;
    }

    const QString canonical = info.canonicalFilePath();
    if (canonical.isEmpty() || !QFileInfo(canonical).isReadable()) {
        emit message(tr("Cannot read this folder"), true);
        return false;
    }
    if (canonical == m_path) {
        refresh();
        return true;
    }

    if (!m_path.isEmpty())
        m_back.append(m_path);
    m_forward.clear();
    setPath(canonical);
    return true;
}

void Backend::goUp()
{
    const QString parent = parentPath();
    if (!parent.isEmpty())
        goTo(parent);
}

void Backend::goBack()
{
    if (m_back.isEmpty())
        return;
    m_forward.append(m_path);
    setPath(m_back.takeLast());
}

void Backend::goForward()
{
    if (m_forward.isEmpty())
        return;
    m_back.append(m_path);
    setPath(m_forward.takeLast());
}

void Backend::goHome()
{
    goTo(QDir::homePath());
}

void Backend::refresh()
{
    if (!QFileInfo(m_path).isDir()) {
        emit message(tr("This folder is no longer available"), true);
        goHome();
        return;
    }
    reload();
}

void Backend::reload()
{
    // A scan runs in the background; the old results stay visible until the
    // new ones arrive, and file operations just restart it.
    if (m_recursiveSearch && !m_filter.trimmed().isEmpty()) {
        m_searchTimer.start();
        return;
    }

    QDir directory(m_path);
    QFileInfoList infos;
    if (directory.exists() && QFileInfo(m_path).isReadable())
        infos = directory.entryInfoList(
            QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System, QDir::NoSort);
    else
        emit message(tr("Cannot read this folder"), true);

    QVector<Entry> all;
    all.reserve(infos.size());
    for (const QFileInfo &info : infos) {
        if (info.fileName().isEmpty())
            continue;
        Entry entry;
        entry.name = info.fileName();
        entry.path = info.absoluteFilePath();
        entry.size = info.size();
        entry.modified = info.lastModified();
        entry.suffix = info.suffix().toLower();
        entry.isDir = info.isDir();
        entry.isLink = info.isSymLink();
        entry.hidden = info.isHidden();
        all.append(entry);
    }

    std::sort(all.begin(), all.end(), [this](const Entry &a, const Entry &b) {
        return entryLess(a, b);
    });

    m_all = all;
    applyFilter();
}

void Backend::startSearch()
{
    const QString needle = m_filter.trimmed();
    if (!m_recursiveSearch || needle.isEmpty())
        return;

    const quint64 token = ++m_searchToken;
    const QString root = m_path;
    const bool showHidden = m_showHidden;
    QPointer<Backend> self(this);

    QThreadPool::globalInstance()->start(new SearchTask([self, token, root, needle, showHidden] {
        QVector<Entry> found;
        const QDir base(root);
        QDirIterator it(root,
                        QDir::AllEntries | QDir::NoDotAndDotDot | QDir::System
                            | (showHidden ? QDir::Hidden : QDir::NoFilter),
                        QDirIterator::Subdirectories);
        while (it.hasNext() && found.size() < searchLimit) {
            it.next();
            const QFileInfo info = it.fileInfo();
            if (info.fileName().isEmpty()
                || !info.fileName().contains(needle, Qt::CaseInsensitive))
                continue;

            Entry entry;
            entry.name = info.fileName();
            entry.path = info.absoluteFilePath();
            entry.relative = base.relativeFilePath(entry.path);
            entry.size = info.size();
            entry.modified = info.lastModified();
            entry.suffix = info.suffix().toLower();
            entry.isDir = info.isDir();
            entry.isLink = info.isSymLink();
            entry.hidden = info.isHidden();
            found.append(entry);
        }

        // A newer keystroke bumps the token, so stale scans are dropped.
        QMetaObject::invokeMethod(self, [self, token, found] {
            if (!self || token != self->m_searchToken)
                return;
            self->m_all = found;
            self->applyFilter();
        }, Qt::QueuedConnection);
    }));
}

void Backend::applyFilter()
{
    QVector<Entry> visible;
    const QString needle = m_filter.trimmed();
    visible.reserve(m_all.size());
    for (const auto &entry : m_all) {
        if (entry.hidden && !m_showHidden)
            continue;
        if (!needle.isEmpty() && !entry.name.contains(needle, Qt::CaseInsensitive))
            continue;
        visible.append(entry);
    }

    beginResetModel();
    m_entries = visible;
    endResetModel();

    QSet<QString> present;
    present.reserve(m_entries.size());
    for (const auto &entry : m_entries)
        present.insert(entry.path);

    if (!m_pendingSelection.isEmpty()) {
        const QString pending = m_pendingSelection;
        m_pendingSelection.clear();
        if (present.contains(pending)) {
            m_currentPath = pending;
            m_selectedPaths = {pending};
        }
    }

    if (!m_currentPath.isEmpty() && !present.contains(m_currentPath)) {
        m_currentPath.clear();
        m_selectedPaths.clear();
    }

    if (m_currentPath.isEmpty()) {
        if (!m_entries.isEmpty()) {
            int row = 0;
            if (m_restoreRow >= 0)
                row = qBound(0, m_restoreRow, m_entries.size() - 1);
            m_currentPath = m_entries.at(row).path;
            m_selectedPaths = {m_currentPath};
        } else {
            m_selectedPaths.clear();
        }
    } else {
        QSet<QString> kept;
        for (const QString &path : m_selectedPaths)
            if (present.contains(path))
                kept.insert(path);
        m_selectedPaths = kept;
    }
    m_restoreRow = -1;

    updateCurrentInfo();
    emit countChanged();
    emit selectionChanged();
    emit statusChanged();
    watchCurrentFolder();
}

void Backend::watchCurrentFolder()
{
    const QStringList watched = m_watcher.files() + m_watcher.directories();
    if (!watched.isEmpty())
        m_watcher.removePaths(watched);
    if (!m_path.isEmpty() && QFileInfo(m_path).isDir())
        m_watcher.addPath(m_path);
}

void Backend::applySelection(const QSet<QString> &paths, const QString &current)
{
    m_selectedPaths = paths;
    m_currentPath = current;
    updateCurrentInfo();
    if (!m_entries.isEmpty())
        emit dataChanged(index(0), index(m_entries.size() - 1), {SelectedRole});
    emit selectionChanged();
    emit statusChanged();
}

void Backend::open(int row)
{
    if (row < 0 || row >= m_entries.size())
        return;
    const Entry entry = m_entries.at(row);
    select(row);
    if (entry.isDir) {
        goTo(entry.path);
        return;
    }

    // Ask the desktop which application owns this file type and launch it
    // directly. When nothing is registered, offer the picker instead of
    // leaving the double click without any visible result.
    const QMimeType mime = QMimeDatabase().mimeTypeForFile(entry.path,
                                                           QMimeDatabase::MatchExtension);
    const QString desktopFile = desktopFileForId(defaultDesktopId(mime.name()));
    if (!desktopFile.isEmpty() && launchDesktopEntry(desktopFile, entry.path))
        return;
    emit openWithRequested(entry.path);
}

// Every installed application that can take a file. Apps that declare the
// file's MIME type come first, then the rest, so a text file can still be
// handed to an editor that only lists its own project format.
QVariantList Backend::openWithApps(const QString &path) const
{
    QVariantList apps;
    const QFileInfo info(path);
    if (!info.isFile())
        return apps;

    const QMimeType mime = QMimeDatabase().mimeTypeForFile(path, QMimeDatabase::MatchExtension);
    QSet<QString> accepted;
    accepted.insert(mime.name());
    for (const QString &ancestor : mime.allAncestors())
        accepted.insert(ancestor);
    const QString defaultId = defaultDesktopId(mime.name());

    QStringList directories;
    for (const QString &data : QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation))
        directories.append(data + "/applications");
    directories.removeDuplicates();

    QSet<QString> seen;
    for (const QString &directory : directories) {
        QDirIterator it(directory, {"*.desktop"}, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString file = it.next();
            const QString id = QDir(directory).relativeFilePath(file).replace('/', '-');
            if (seen.contains(id))
                continue;
            seen.insert(id);

            const QHash<QString, QString> values = readDesktopEntry(file);
            if (values.value("Type", "Application") != "Application")
                continue;
            if (values.value("Hidden") == "true" || values.value("NoDisplay") == "true")
                continue;
            if (values.value("Terminal") == "true")
                continue;

            const QString exec = values.value("Exec");
            const bool takesFiles = exec.contains("%f", Qt::CaseInsensitive)
                || exec.contains("%u", Qt::CaseInsensitive);
            if (!takesFiles || !desktopExecExists(exec))
                continue;
            const QString tryExec = values.value("TryExec");
            if (!tryExec.isEmpty() && QStandardPaths::findExecutable(tryExec).isEmpty())
                continue;

            bool matches = false;
            for (const QString &type : values.value("MimeType").split(';', Qt::SkipEmptyParts)) {
                if (accepted.contains(type.trimmed())) {
                    matches = true;
                    break;
                }
            }

            const QString name = localizedDesktopName(values);
            if (name.isEmpty())
                continue;

            QVariantMap app;
            app.insert("name", name);
            app.insert("desktopFile", file);
            app.insert("desktopId", id);
            app.insert("isDefault", id == defaultId);
            app.insert("matches", matches);
            apps.append(app);
        }
    }

    std::stable_sort(apps.begin(), apps.end(), [this](const QVariant &left, const QVariant &right) {
        const QVariantMap a = left.toMap();
        const QVariantMap b = right.toMap();
        const bool aDefault = a.value("isDefault").toBool();
        const bool bDefault = b.value("isDefault").toBool();
        if (aDefault != bDefault)
            return aDefault;
        const bool aMatches = a.value("matches").toBool();
        const bool bMatches = b.value("matches").toBool();
        if (aMatches != bMatches)
            return aMatches;
        return m_collator.compare(a.value("name").toString(), b.value("name").toString()) < 0;
    });
    return apps;
}

bool Backend::openWith(const QString &path, const QString &desktopFile)
{
    const QFileInfo info(path);
    if (!info.exists() || !QFileInfo(desktopFile).isFile()) {
        emit message(tr("No application can open %1").arg(info.fileName()), true);
        return false;
    }
    if (!launchDesktopEntry(desktopFile, path)) {
        emit message(tr("No application can open %1").arg(info.fileName()), true);
        return false;
    }
    return true;
}

// Writes the same [Default Applications] line that xdg-mime would write, but
// without spawning a helper and without disturbing the other associations in
// the user's mimeapps.list.
bool Backend::setDefaultApp(const QString &path, const QString &desktopFile)
{
    const QFileInfo info(path);
    if (!info.exists() || !QFileInfo(desktopFile).isFile())
        return false;

    QString id = QFileInfo(desktopFile).fileName();
    const QString applications = QFileInfo(desktopFile).absolutePath();
    if (applications.endsWith("/applications")) {
        // A nested entry is addressed with dashes instead of slashes.
        id = QDir(applications).relativeFilePath(desktopFile).replace('/', '-');
    }

    const QMimeType mime = QMimeDatabase().mimeTypeForFile(path,
                                                           QMimeDatabase::MatchExtension);
    const QString configDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    QDir().mkpath(configDir);
    const QString filePath = configDir + "/mimeapps.list";

    QStringList lines;
    QFile input(filePath);
    if (input.open(QIODevice::ReadOnly)) {
        lines = QString::fromUtf8(input.readAll()).split('\n');
        input.close();
    }

    const QString key = mime.name();
    int section = -1;
    int sectionEnd = lines.size();
    bool replaced = false;
    for (int i = 0; i < lines.size(); ++i) {
        const QString line = lines.at(i).trimmed();
        if (line.startsWith('[')) {
            if (section >= 0 && sectionEnd == lines.size())
                sectionEnd = i;
            section = line == "[Default Applications]" ? i : -1;
            continue;
        }
        if (section >= 0 && line.startsWith(key + "=")) {
            lines[i] = key + "=" + id;
            replaced = true;
        }
    }
    if (!replaced) {
        if (section < 0) {
            if (!lines.isEmpty() && !lines.last().isEmpty())
                lines.append(QString());
            lines.append("[Default Applications]");
            section = lines.size() - 1;
            sectionEnd = lines.size();
        }
        lines.insert(sectionEnd, key + "=" + id);
    }

    QSaveFile output(filePath);
    if (!output.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    output.write(lines.join('\n').toUtf8());
    if (!output.commit())
        return false;

    QString appName = localizedDesktopName(readDesktopEntry(desktopFile));
    if (appName.isEmpty())
        appName = QFileInfo(desktopFile).completeBaseName();
    emit message(tr("%1 is now the default for this file type").arg(appName), false);
    return true;
}

void Backend::extractArchive(const QString &path)
{
    const QFileInfo info(path);
    if (!info.isFile())
        return;
    const QString program = QStandardPaths::findExecutable("bsdtar");
    if (program.isEmpty()) {
        emit message(tr("bsdtar is not installed"), true);
        return;
    }

    QString name = info.fileName();
    for (const char *suffix : {".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst", ".tgz",
                               ".zip", ".7z", ".rar", ".tar", ".gz", ".xz", ".bz2", ".zst"}) {
        if (name.endsWith(QString::fromLatin1(suffix), Qt::CaseInsensitive)) {
            name.chop(qstrlen(suffix));
            break;
        }
    }
    if (name.isEmpty())
        name = info.completeBaseName();
    const QString destination = uniqueDestination(m_path, name, true);
    if (!QDir().mkpath(destination)) {
        emit message(tr("Could not create %1").arg(destination), true);
        return;
    }

    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process, destination](int code, QProcess::ExitStatus) {
        process->deleteLater();
        if (code != 0) {
            emit message(tr("Could not extract the archive"), true);
            return;
        }
        m_pendingSelection = destination;
        reload();
        emit message(tr("Extracted to %1").arg(QFileInfo(destination).fileName()), false);
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart)
            return;
        process->deleteLater();
        emit message(tr("bsdtar is not installed"), true);
    });
    process->start(program, {"-xf", info.absoluteFilePath(), "-C", destination});
}

void Backend::compressSelection()
{
    const QStringList paths = selectedPathsOrCurrent();
    if (paths.isEmpty()) {
        emit message(tr("Nothing is selected"), false);
        return;
    }
    const QString program = QStandardPaths::findExecutable("bsdtar");
    if (program.isEmpty()) {
        emit message(tr("bsdtar is not installed"), true);
        return;
    }

    QString name = paths.size() == 1 ? QFileInfo(paths.first()).completeBaseName()
                                     : tr("Archive");
    if (name.isEmpty())
        name = tr("Archive");
    const QString destination = uniqueDestination(m_path, name + ".zip", false);

    QStringList arguments{"-caf", destination, "--"};
    for (const QString &path : paths)
        arguments.append(QFileInfo(path).fileName());

    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process, destination](int code, QProcess::ExitStatus) {
        process->deleteLater();
        if (code != 0) {
            emit message(tr("Could not create the archive"), true);
            return;
        }
        m_pendingSelection = destination;
        reload();
        emit message(tr("Created %1").arg(QFileInfo(destination).fileName()), false);
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart)
            return;
        process->deleteLater();
        emit message(tr("bsdtar is not installed"), true);
    });
    process->setWorkingDirectory(m_path);
    process->start(program, arguments);
}

bool Backend::isDirectory(int row) const
{
    return row >= 0 && row < m_entries.size() && m_entries.at(row).isDir;
}

QVariantList Backend::selectedUrls() const
{
    QVariantList urls;
    for (const QString &path : selectedPathsOrCurrent())
        urls.append(QUrl::fromLocalFile(path).toString());
    return urls;
}

// Drops from prom itself and from other applications share one path: every
// source is copied or moved into the target folder, and a name collision gets
// the same " (2)" suffix as paste instead of overwriting anything.
void Backend::dropPaths(const QVariantList &paths, const QString &directory, bool move)
{
    const QFileInfo targetInfo(directory);
    const QString target = targetInfo.canonicalFilePath();
    if (target.isEmpty() || !targetInfo.isDir()) {
        emit message(tr("Cannot drop here"), true);
        return;
    }

    QStringList sources;
    for (const QVariant &value : paths) {
        QString path = value.toString();
        const QUrl url(path);
        if (url.isLocalFile())
            path = url.toLocalFile();
        else if (!url.scheme().isEmpty())
            continue;
        if (!path.isEmpty() && QFileInfo::exists(path))
            sources.append(path);
    }
    sources.removeDuplicates();
    if (sources.isEmpty())
        return;

    int done = 0;
    int failed = 0;
    QString lastCreated;
    for (const QString &source : sources) {
        const QFileInfo info(source);
        const QString sourcePath = info.canonicalFilePath();
        if (move && QFileInfo(info.absolutePath()).canonicalFilePath() == target)
            continue;
        if (info.isDir() && (target == sourcePath || target.startsWith(sourcePath + '/'))) {
            ++failed;
            continue;
        }

        const QString destination = uniqueDestination(target, info.fileName(), info.isDir());
        const bool ok = move ? moveEntry(source, destination) : copyEntry(source, destination);
        if (ok) {
            ++done;
            lastCreated = destination;
        } else {
            ++failed;
        }
    }

    if (done > 0) {
        reload();
        if (target == m_path && !lastCreated.isEmpty()) {
            for (int row = 0; row < m_entries.size(); ++row) {
                if (m_entries.at(row).path == lastCreated) {
                    select(row);
                    break;
                }
            }
        }
        emit message(move ? tr("Moved %n items", "", done)
                          : tr("Copied %n items", "", done), false);
    }
    if (failed > 0)
        emit message(tr("%n items could not be dropped", "", failed), true);
}

void Backend::select(int row, bool toggle, bool range)
{
    if (row < 0 || row >= m_entries.size())
        return;
    const QString path = m_entries.at(row).path;
    const int anchor = currentRow();

    if (range && anchor >= 0) {
        QSet<QString> paths;
        for (int i = qMin(anchor, row); i <= qMax(anchor, row); ++i)
            paths.insert(m_entries.at(i).path);
        applySelection(paths, path);
        return;
    }
    if (toggle) {
        QSet<QString> paths = m_selectedPaths;
        if (paths.contains(path))
            paths.remove(path);
        else
            paths.insert(path);
        applySelection(paths, path);
        return;
    }
    applySelection({path}, path);
}

void Backend::moveCurrent(int delta)
{
    if (m_entries.isEmpty())
        return;
    const int row = currentRow();
    const int target = qBound(0, (row < 0 ? 0 : row) + delta, m_entries.size() - 1);
    select(target);
}

void Backend::selectAll()
{
    if (m_entries.isEmpty())
        return;
    QSet<QString> paths;
    paths.reserve(m_entries.size());
    for (const auto &entry : m_entries)
        paths.insert(entry.path);
    const QString current = m_currentPath.isEmpty() ? m_entries.first().path : m_currentPath;
    applySelection(paths, current);
}

QStringList Backend::selectedPathsOrCurrent() const
{
    QStringList paths;
    for (const auto &entry : m_entries)
        if (m_selectedPaths.contains(entry.path))
            paths.append(entry.path);
    if (paths.isEmpty() && !m_currentPath.isEmpty())
        paths.append(m_currentPath);
    return paths;
}

void Backend::copySelection()
{
    const QStringList paths = selectedPathsOrCurrent();
    if (paths.isEmpty()) {
        emit message(tr("Nothing is selected"), false);
        return;
    }
    m_clipboard = paths;
    m_cut = false;
    writeSystemClipboard(false);
    emit clipboardChanged();
    emit statusChanged();
    emit message(tr("Copied %n items", "", paths.size()), false);
}

void Backend::cutSelection()
{
    const QStringList paths = selectedPathsOrCurrent();
    if (paths.isEmpty()) {
        emit message(tr("Nothing is selected"), false);
        return;
    }
    m_clipboard = paths;
    m_cut = true;
    writeSystemClipboard(true);
    emit clipboardChanged();
    emit statusChanged();
    emit message(tr("Cut %n items", "", paths.size()), false);
}

// Other applications understand a file list only as text/uri-list. The cut
// marker follows the convention KDE uses, so a paste elsewhere moves the files
// instead of copying them.
void Backend::writeSystemClipboard(bool cut) const
{
    if (m_clipboard.isEmpty()) {
        QGuiApplication::clipboard()->clear();
        return;
    }
    QMimeData *mime = new QMimeData;
    QList<QUrl> urls;
    for (const QString &path : m_clipboard)
        urls.append(QUrl::fromLocalFile(path));
    mime->setUrls(urls);
    if (cut) {
        mime->setData("application/x-prom-cut", "1");
        mime->setData("application/x-kde-cutselection", "1");
    }
    QGuiApplication::clipboard()->setMimeData(mime);
}

// prom owns its own clipboard so it keeps working without a clipboard manager,
// but a file list copied in another application is honoured too.
QStringList Backend::clipboardSources(bool *cut) const
{
    if (cut)
        *cut = m_cut;
    if (const QMimeData *mime = QGuiApplication::clipboard()->mimeData()) {
        if (mime->hasUrls()) {
            QStringList paths;
            for (const QUrl &url : mime->urls())
                if (url.isLocalFile())
                    paths.append(url.toLocalFile());
            if (!paths.isEmpty()) {
                if (cut)
                    *cut = mime->data("application/x-prom-cut") == "1"
                        || mime->data("application/x-kde-cutselection") == "1";
                return paths;
            }
        }
    }
    return m_clipboard;
}

void Backend::paste()
{
    bool wasCut = m_cut;
    const QStringList sources = clipboardSources(&wasCut);
    if (sources.isEmpty()) {
        emit message(tr("Nothing to paste"), false);
        return;
    }

    QStringList created;
    QStringList remaining;
    int failed = 0;

    for (const QString &source : sources) {
        const QFileInfo info(source);
        if (!info.exists()) {
            ++failed;
            continue;
        }
        // Cutting and pasting inside the same folder changes nothing.
        if (wasCut && info.absolutePath() == m_path)
            continue;
        // A folder cannot be copied into itself.
        if (info.isDir() && (m_path == source || m_path.startsWith(source + "/"))) {
            ++failed;
            remaining.append(source);
            continue;
        }

        const QString destination = uniqueDestination(m_path, info.fileName(), info.isDir());
        const bool ok = wasCut ? moveEntry(source, destination) : copyEntry(source, destination);
        if (ok)
            created.append(destination);
        else {
            ++failed;
            remaining.append(source);
        }
    }

    if (wasCut) {
        m_clipboard = remaining;
        if (m_clipboard.isEmpty())
            m_cut = false;
        writeSystemClipboard(m_cut);
        emit clipboardChanged();
        emit statusChanged();
    }

    if (!created.isEmpty()) {
        m_selectedPaths.clear();
        for (const QString &path : created)
            m_selectedPaths.insert(path);
        m_currentPath = created.first();
        m_restoreRow = -1;
        reload();
    }

    if (failed > 0)
        emit message(tr("Could not paste %n items", "", failed), true);
    else if (!created.isEmpty())
        emit message(wasCut ? tr("Moved %n items", "", created.size())
                            : tr("Copied %n items", "", created.size()), false);
}

void Backend::pasteAsync()
{
    bool wasCut = m_cut;
    const QStringList sources = clipboardSources(&wasCut);
    if (sources.isEmpty()) {
        emit message(tr("Nothing to paste"), false);
        return;
    }
    startTransfer(sources, m_path, wasCut, wasCut);
}

void Backend::dropPathsAsync(const QVariantList &paths, const QString &directory, bool move)
{
    const QFileInfo targetInfo(directory);
    const QString target = targetInfo.canonicalFilePath();
    if (target.isEmpty() || !targetInfo.isDir()) {
        emit message(tr("Cannot drop here"), true);
        return;
    }

    QStringList sources;
    for (const QVariant &value : paths) {
        QString path = value.toString();
        const QUrl url(path);
        if (url.isLocalFile())
            path = url.toLocalFile();
        else if (!url.scheme().isEmpty())
            continue;
        if (!path.isEmpty() && QFileInfo::exists(path))
            sources.append(path);
    }
    sources.removeDuplicates();
    if (!sources.isEmpty())
        startTransfer(sources, target, move, false);
}

void Backend::setOperation(bool running, const QString &text, int progress)
{
    m_operationRunning = running;
    m_operationText = text;
    m_operationProgress = progress;
    emit operationChanged();
}

void Backend::cancelOperation()
{
    if (!m_operationRunning || !m_cancelFlag)
        return;
    *m_cancelFlag = true;
    m_operationText = tr("Cancelling…");
    emit operationChanged();
}

// Large copies run on the thread pool. The worker reports bytes, not files, so
// one big video does not look frozen, and the cancel flag is checked between
// every block and every directory entry.
void Backend::startTransfer(const QStringList &sources, const QString &target, bool move,
                            bool updateClipboard)
{
    if (m_operationRunning) {
        emit message(tr("Another operation is running"), true);
        return;
    }
    if (sources.isEmpty())
        return;

    m_cancelFlag = QSharedPointer<std::atomic_bool>::create(false);
    const QSharedPointer<std::atomic_bool> cancel = m_cancelFlag;
    QPointer<Backend> self(this);
    const QString targetCopy = target;
    const QStringList sourcesCopy = sources;

    setOperation(true, move ? tr("Preparing to move…") : tr("Preparing to copy…"), -1);

    QThreadPool::globalInstance()->start(new SearchTask([self, sourcesCopy, targetCopy, move,
                                                         updateClipboard, cancel] {
        QElapsedTimer throttle;
        throttle.start();

        qint64 total = 0;
        QVector<qint64> sizes;
        sizes.reserve(sourcesCopy.size());
        for (const QString &source : sourcesCopy) {
            const qint64 size = treeSize(source, cancel.data());
            sizes.append(size);
            total += size;
            if (*cancel)
                break;
        }

        qint64 done = 0;
        int failed = 0;
        bool cancelled = false;
        QStringList created;
        QStringList remaining;

        auto report = [&](const QString &name, bool force) {
            if (!self)
                return;
            if (!force && throttle.elapsed() < 80)
                return;
            throttle.restart();
            const int progress = total > 0
                ? int(qMin<qint64>(100, done * 100 / total)) : -1;
            const QString text = QString("%1 · %2 / %3 · %4")
                .arg(move ? Backend::tr("Moving") : Backend::tr("Copying"),
                     formatSize(done), formatSize(total), name);
            QMetaObject::invokeMethod(self, [self, text, progress] {
                if (self)
                    self->setOperation(true, text, progress);
            }, Qt::QueuedConnection);
        };

        std::function<bool(const QString &, const QString &)> copyOne;
        copyOne = [&](const QString &source, const QString &destination) -> bool {
            if (*cancel)
                return false;
            const QFileInfo info(source);
            if (info.isSymLink())
                return QFile::link(info.symLinkTarget(), destination);
            if (info.isDir()) {
                if (!QDir().mkpath(destination))
                    return false;
                const QFileInfoList children = QDir(source).entryInfoList(
                    QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
                for (const QFileInfo &child : children) {
                    if (*cancel)
                        return false;
                    if (!copyOne(child.filePath(), destination + "/" + child.fileName()))
                        return false;
                }
                return true;
            }
            QFile input(source);
            if (!input.open(QIODevice::ReadOnly))
                return false;
            QFile output(destination);
            if (!output.open(QIODevice::WriteOnly | QIODevice::Truncate))
                return false;
            char buffer[1 << 20];
            while (true) {
                if (*cancel)
                    return false;
                const qint64 read = input.read(buffer, sizeof(buffer));
                if (read <= 0)
                    break;
                if (output.write(buffer, read) != read)
                    return false;
                done += read;
                report(info.fileName(), false);
            }
            output.close();
            QFile::setPermissions(destination, input.permissions());
            return true;
        };

        for (int i = 0; i < sourcesCopy.size(); ++i) {
            const QString &source = sourcesCopy.at(i);
            if (*cancel) {
                cancelled = true;
                remaining.append(source);
                continue;
            }
            const QFileInfo info(source);
            if (!info.exists()) {
                ++failed;
                continue;
            }
            const QString sourcePath = info.canonicalFilePath();
            if (move && QFileInfo(info.absolutePath()).canonicalFilePath()
                    == QFileInfo(targetCopy).canonicalFilePath())
                continue;
            if (info.isDir() && (targetCopy == sourcePath
                                 || targetCopy.startsWith(sourcePath + "/"))) {
                ++failed;
                remaining.append(source);
                continue;
            }

            if (!self)
                break;
            const QString destination = self->uniqueDestination(targetCopy, info.fileName(),
                                                                info.isDir());
            bool ok = false;
            bool renamed = false;
            if (move) {
                if (info.isDir())
                    renamed = QDir().rename(source, destination);
                else
                    renamed = QFile::rename(source, destination);
                ok = renamed;
                if (ok)
                    done += sizes.value(i);
            }
            if (!ok)
                ok = copyOne(source, destination);
            if (!ok) {
                if (*cancel)
                    cancelled = true;
                else
                    ++failed;
                if (info.isDir())
                    QDir(destination).removeRecursively();
                else
                    QFile::remove(destination);
                remaining.append(source);
                continue;
            }
            if (move && !renamed) {
                const bool removed = info.isDir() ? QDir(source).removeRecursively()
                                                  : QFile::remove(source);
                if (!removed) {
                    if (info.isDir())
                        QDir(destination).removeRecursively();
                    else
                        QFile::remove(destination);
                    ++failed;
                    remaining.append(source);
                    continue;
                }
            }
            created.append(destination);
            report(info.fileName(), true);
        }

        if (*cancel && !cancelled)
            cancelled = true;
        if (self)
            QMetaObject::invokeMethod(self, [self, created, remaining, failed, cancelled, move,
                                             updateClipboard, targetCopy] {
                if (self)
                    self->finishTransfer(created, remaining, failed, cancelled, move,
                                         updateClipboard, targetCopy);
            }, Qt::QueuedConnection);
    }));
}

void Backend::finishTransfer(const QStringList &created, const QStringList &remaining, int failed,
                             bool cancelled, bool move, bool updateClipboard, const QString &target)
{
    m_operationRunning = false;
    m_operationProgress = 0;
    m_operationText.clear();
    m_cancelFlag.reset();

    if (updateClipboard) {
        m_clipboard = remaining;
        if (m_clipboard.isEmpty())
            m_cut = false;
        writeSystemClipboard(m_cut);
        emit clipboardChanged();
        emit statusChanged();
    }

    if (!created.isEmpty() && QFileInfo(target).canonicalFilePath() == m_path) {
        m_selectedPaths.clear();
        for (const QString &path : created)
            m_selectedPaths.insert(path);
        m_currentPath = created.first();
        m_restoreRow = -1;
        reload();
    } else if (!created.isEmpty()) {
        reload();
    }

    emit operationChanged();
    if (cancelled)
        emit message(tr("Operation cancelled"), false);
    else if (failed > 0)
        emit message(tr("Could not process %n items", "", failed), true);
    else if (!created.isEmpty())
        emit message(move ? tr("Moved %n items", "", created.size())
                          : tr("Copied %n items", "", created.size()), false);
}

QString Backend::validateName(const QString &name) const
{
    if (name.isEmpty())
        return tr("Name cannot be empty");
    if (name.contains('/'))
        return tr("A name cannot contain /");
    if (name == "." || name == "..")
        return tr("That name is reserved");
    return {};
}

QString Backend::createFolder(const QString &name)
{
    const QString cleaned = name.trimmed();
    const QString error = validateName(cleaned);
    if (!error.isEmpty())
        return error;

    const QString destination = m_path + "/" + cleaned;
    if (QFileInfo::exists(destination))
        return tr("A file named %1 already exists").arg(cleaned);
    if (!QDir(m_path).mkdir(cleaned))
        return tr("Could not create folder %1").arg(cleaned);

    m_pendingSelection = destination;
    m_currentPath.clear();
    m_selectedPaths.clear();
    m_restoreRow = -1;
    reload();
    return {};
}

QString Backend::createFile(const QString &name)
{
    const QString cleaned = name.trimmed();
    const QString error = validateName(cleaned);
    if (!error.isEmpty())
        return error;

    const QString destination = m_path + "/" + cleaned;
    if (QFileInfo::exists(destination))
        return tr("A file named %1 already exists").arg(cleaned);

    // NewOnly keeps an existing file safe even if it appears between the check
    // and the open.
    QFile file(destination);
    if (!file.open(QIODevice::WriteOnly | QIODevice::NewOnly))
        return tr("Could not create file %1").arg(cleaned);
    file.close();

    m_pendingSelection = destination;
    m_currentPath.clear();
    m_selectedPaths.clear();
    m_restoreRow = -1;
    reload();
    return {};
}

QString Backend::suggestedFileName(const QString &extension) const
{
    QString suffix = extension.trimmed();
    if (!suffix.isEmpty() && !suffix.startsWith('.'))
        suffix.prepend('.');
    const QString base = tr("New file");
    QString candidate = base + suffix;
    for (int number = 2; QFileInfo::exists(m_path + "/" + candidate); ++number)
        candidate = base + " " + QString::number(number) + suffix;
    return candidate;
}

QString Backend::renameCurrent(const QString &name)
{
    if (m_selectedPaths.size() > 1)
        return tr("Rename one item at a time");

    QString path = m_currentPath;
    if (path.isEmpty())
        for (const auto &entry : m_entries)
            if (m_selectedPaths.contains(entry.path)) {
                path = entry.path;
                break;
            }
    if (path.isEmpty())
        return tr("Nothing is selected");

    const QFileInfo info(path);
    const QString cleaned = name.trimmed();
    QString error = validateName(cleaned);
    if (!error.isEmpty())
        return error;
    if (cleaned == info.fileName())
        return {};

    const QString destination = info.absolutePath() + "/" + cleaned;
    if (QFileInfo::exists(destination))
        return tr("A file named %1 already exists").arg(cleaned);
    if (!QDir().rename(path, destination))
        return tr("Could not rename %1").arg(info.fileName());

    m_pendingSelection = destination;
    m_currentPath.clear();
    m_selectedPaths.clear();
    m_restoreRow = -1;
    reload();
    return {};
}

void Backend::trashSelection()
{
    trashPaths(selectedPathsOrCurrent());
}

// Dropping onto the Trash place accepts the same URLs as any other drop.
void Backend::dropToTrash(const QVariantList &paths)
{
    if (inTrash())
        return;

    QStringList list;
    for (const QVariant &value : paths) {
        QString path = value.toString();
        const QUrl url(path);
        if (url.isLocalFile())
            path = url.toLocalFile();
        else if (!url.scheme().isEmpty())
            continue;
        if (!path.isEmpty() && QFileInfo::exists(path))
            list.append(path);
    }
    list.removeDuplicates();
    trashPaths(list);
}

void Backend::trashPaths(const QStringList &paths)
{
    if (paths.isEmpty())
        return;

    const int row = currentRow();
    int trashed = 0;
    int failed = 0;
    for (const QString &path : paths) {
        if (QFile::moveToTrash(path)) {
            ++trashed;
            m_selectedPaths.remove(path);
            if (m_currentPath == path)
                m_currentPath.clear();
        } else {
            ++failed;
        }
    }
    m_restoreRow = row;
    reload();

    if (failed > 0)
        emit message(tr("%n items could not be moved to trash", "", failed), true);
    else
        emit message(tr("%n items moved to trash", "", trashed), false);
}

void Backend::deletePermanently()
{
    if (!inTrash()) {
        emit message(tr("Permanent delete is only available in the Trash"), true);
        return;
    }

    const QStringList paths = selectedPathsOrCurrent();
    if (paths.isEmpty())
        return;

    const QString filesRoot = trashPath();
    const QString infoRoot = trashRoot() + "/info";
    const int row = currentRow();
    int removed = 0;
    int failed = 0;
    for (const QString &path : paths) {
        // Only ever touch entries that really live in the trash folder.
        if (!path.startsWith(filesRoot + "/")) {
            ++failed;
            continue;
        }
        const QFileInfo info(path);
        const bool ok = info.isDir() && !info.isSymLink()
                        ? QDir(path).removeRecursively()
                        : QFile::remove(path);
        if (!ok) {
            ++failed;
            continue;
        }
        QFile::remove(infoRoot + "/" + info.fileName() + ".trashinfo");
        m_selectedPaths.remove(path);
        if (m_currentPath == path)
            m_currentPath.clear();
        ++removed;
    }

    m_restoreRow = row;
    reload();

    if (failed > 0)
        emit message(tr("%n items could not be deleted", "", failed), true);
    else
        emit message(tr("%n items deleted forever", "", removed), false);
}

void Backend::restoreSelection()
{
    if (!inTrash()) {
        emit message(tr("Restore is only available in the Trash"), true);
        return;
    }

    const QStringList paths = selectedPathsOrCurrent();
    if (paths.isEmpty())
        return;

    const QString filesRoot = trashPath();
    const QString infoRoot = trashRoot() + "/info";
    const int row = currentRow();
    int restored = 0;
    int failed = 0;
    for (const QString &path : paths) {
        if (!path.startsWith(filesRoot + "/")) {
            ++failed;
            continue;
        }
        const QFileInfo info(path);
        const QString infoFile = infoRoot + "/" + info.fileName() + ".trashinfo";
        const QString original = trashOriginalPath(infoFile);
        if (original.isEmpty()) {
            ++failed;
            continue;
        }

        // The original folder may have been removed since; recreate it and
        // never overwrite a file that took the old name in the meantime.
        const QFileInfo originalInfo(original);
        if (!QDir().mkpath(originalInfo.absolutePath())) {
            ++failed;
            continue;
        }
        QString destination = original;
        if (QFileInfo::exists(destination))
            destination = uniqueDestination(originalInfo.absolutePath(),
                                            originalInfo.fileName(), info.isDir());
        if (!QFile::rename(path, destination)) {
            ++failed;
            continue;
        }
        QFile::remove(infoFile);
        m_selectedPaths.remove(path);
        if (m_currentPath == path)
            m_currentPath.clear();
        ++restored;
    }

    m_restoreRow = row;
    reload();
    if (failed > 0)
        emit message(tr("%n items could not be restored", "", failed), true);
    else
        emit message(tr("%n items restored", "", restored), false);
}

void Backend::emptyTrash()
{
    const QString filesRoot = trashPath();
    const QString infoRoot = trashRoot() + "/info";
    QDir files(filesRoot);
    if (!files.exists()) {
        emit message(tr("The Trash is already empty"), false);
        return;
    }

    int removed = 0;
    int failed = 0;
    const QFileInfoList entries = files.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot
                                                      | QDir::Hidden | QDir::System);
    for (const QFileInfo &entry : entries) {
        const bool ok = entry.isDir() && !entry.isSymLink()
                        ? QDir(entry.absoluteFilePath()).removeRecursively()
                        : QFile::remove(entry.absoluteFilePath());
        if (!ok) {
            ++failed;
            continue;
        }
        QFile::remove(infoRoot + "/" + entry.fileName() + ".trashinfo");
        ++removed;
    }

    // Metadata can outlive its file when something else removed it. Emptying
    // the trash should leave no stale .trashinfo behind either.
    QDir infoDirectory(infoRoot);
    const QFileInfoList staleInfos = infoDirectory.entryInfoList(
        {"*.trashinfo"}, QDir::Files | QDir::Hidden | QDir::System);
    for (const QFileInfo &info : staleInfos) {
        const QString name = info.fileName();
        const QString base = name.left(name.size() - 10); // ".trashinfo"
        if (!QFileInfo::exists(filesRoot + "/" + base))
            QFile::remove(info.absoluteFilePath());
    }

    m_selectedPaths.clear();
    m_currentPath.clear();
    if (inTrash())
        reload();

    if (failed > 0)
        emit message(tr("%n items could not be deleted", "", failed), true);
    else if (removed == 0)
        emit message(tr("The Trash is already empty"), false);
    else
        emit message(tr("%n items deleted forever", "", removed), false);
}

void Backend::sortBy(const QString &field)
{
    if (field != "name" && field != "size" && field != "modified" && field != "type")
        return;
    if (field == m_sortField)
        m_sortAscending = !m_sortAscending;
    else {
        m_sortField = field;
        m_sortAscending = true;
    }
    emit sortChanged();
    std::sort(m_all.begin(), m_all.end(), [this](const Entry &a, const Entry &b) {
        return entryLess(a, b);
    });
    applyFilter();
}

void Backend::updateCurrentInfo()
{
    QVariantMap info;
    const Entry *found = nullptr;
    for (const auto &entry : m_entries)
        if (entry.path == m_currentPath) {
            found = &entry;
            break;
        }

    if (found) {
        const Entry &entry = *found;
        info["name"] = entry.name;
        info["path"] = entry.path;
        info["isDir"] = entry.isDir;
        info["isLink"] = entry.isLink;
        info["suffix"] = entry.suffix;
        info["sizeText"] = entry.isDir ? QString() : formatSize(entry.size);
        info["modifiedText"] = entry.modified.isValid()
            ? QLocale().toString(entry.modified, QLocale::ShortFormat) : QString();
        info["linkTarget"] = entry.isLink ? QFileInfo(entry.path).symLinkTarget() : QString();
        info["isImage"] = !entry.isDir && isImage(entry.path);
        info["preview"] = (entry.isDir || info["isImage"].toBool()) ? QString() : previewFor(entry.path);
    }
    m_currentInfo = info;
}

void Backend::updateCrumbs()
{
    QVariantList crumbs;
    const QString home = QDir::homePath();
    auto add = [&crumbs](const QString &label, const QString &path) {
        crumbs.append(QVariantMap{{"label", label}, {"path", path}});
    };

    if (m_path == home) {
        add(tr("Home"), home);
    } else if (m_path.startsWith(home + "/")) {
        add(tr("Home"), home);
        QString accumulated = home;
        const QString rest = m_path.mid(home.size() + 1);
        for (const QString &part : rest.split('/', Qt::SkipEmptyParts)) {
            accumulated += "/" + part;
            add(part, accumulated);
        }
    } else {
        add("/", "/");
        QString accumulated;
        for (const QString &part : m_path.split('/', Qt::SkipEmptyParts)) {
            accumulated += "/" + part;
            add(part, accumulated);
        }
    }
    m_crumbs = crumbs;
    emit crumbsChanged();
}

void Backend::refreshPlaces()
{
    QVariantList places;
    auto add = [&places](const QString &label, const QString &path, const QString &kind) {
        if (path.isEmpty() || !QFileInfo(path).isDir())
            return;
        for (const auto &value : places)
            if (value.toMap().value("path").toString() == path)
                return;
        places.append(QVariantMap{{"label", label}, {"path", path}, {"kind", kind}});
    };
    auto addDefault = [this, &add](const QString &label, const QString &path, const QString &kind) {
        if (path.isEmpty())
            return;
        const QString canonical = QDir(path).canonicalPath();
        const QString key = canonical.isEmpty() ? path : canonical;
        if (m_hiddenPlaces.contains(key))
            return;
        add(label, key, kind);
    };

    addDefault(tr("Home"), QDir::homePath(), "home");
    addDefault(tr("Desktop"), QStandardPaths::writableLocation(QStandardPaths::DesktopLocation), "desktop");
    addDefault(tr("Documents"), QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation), "documents");
    addDefault(tr("Downloads"), QStandardPaths::writableLocation(QStandardPaths::DownloadLocation), "downloads");
    addDefault(tr("Pictures"), QStandardPaths::writableLocation(QStandardPaths::PicturesLocation), "pictures");
    addDefault(tr("Music"), QStandardPaths::writableLocation(QStandardPaths::MusicLocation), "music");
    addDefault(tr("Videos"), QStandardPaths::writableLocation(QStandardPaths::MoviesLocation), "videos");

    // Folders the user pinned to the sidebar keep their own name.
    for (const QString &path : m_customPlaces) {
        QString label = QFileInfo(path).fileName();
        if (label.isEmpty())
            label = path;
        add(label, path, "folder");
    }

    // The freedesktop trash lives on disk as a normal folder, so it can be
    // browsed with the same list as everything else.
    QDir().mkpath(trashPath());
    QDir().mkpath(trashRoot() + "/info");
    add(tr("Trash"), trashPath(), "trash");

    addDefault(tr("Root"), "/", "root");

    if (places != m_places) {
        m_places = places;
        emit placesChanged();
    }

    refreshVolumes();
}

void Backend::refreshVolumes()
{
    QVariantList volumes;
    const QString rootDevice = QStorageInfo("/").device();

    // Mount points that belong to the running system are not places people
    // browse to; a separate /home or a disk under /mnt still is. udisks mounts
    // removable drives under /run/media, which people do browse to.
    auto systemMount = [](const QString &mount) {
        static const QStringList prefixes{"/boot", "/var", "/sys", "/proc", "/run",
                                          "/dev", "/snap", "/nix"};
        if (mount == "/")
            return true;
        if (mount == "/run/media" || mount.startsWith("/run/media/"))
            return false;
        for (const QString &prefix : prefixes)
            if (mount == prefix || mount.startsWith(prefix + "/"))
                return true;
        return false;
    };

    auto addVolume = [&volumes](const QString &label, const QString &mount,
                                const QString &device, qint64 size, const QString &fstype,
                                const QString &disk, bool removable) {
        const QString shown = label.isEmpty() ? QFileInfo(device).fileName() : label;
        volumes.append(QVariantMap{
            {"label", shown},
            {"path", mount},
            {"kind", "disk"},
            {"device", device},
            {"mounted", !mount.isEmpty()},
            {"size", size},
            {"sizeText", QLocale().formattedDataSize(size, 1,
                                                     QLocale::DataSizeTraditionalFormat)},
            {"fstype", fstype},
            {"disk", disk},
            {"removable", removable}});
    };

    // lsblk knows every block device, mounted or not, which is what the
    // sidebar needs: an unmounted disk still has to be visible and mountable.
    QProcess lsblk;
    lsblk.start("lsblk", {"-J", "-b", "-o",
                          "NAME,LABEL,FSTYPE,MOUNTPOINT,SIZE,TYPE,PKNAME,RM,TRAN,MODEL"});
    const bool haveLsblk = lsblk.waitForFinished(2000);
    const QJsonDocument document = haveLsblk
        ? QJsonDocument::fromJson(lsblk.readAllStandardOutput())
        : QJsonDocument();

    if (document.isObject()) {
        QSet<QString> seenDevices;
        std::function<void(const QJsonArray &, const QString &)> collect =
            [&](const QJsonArray &items, const QString &parent) {
            for (const QJsonValue &value : items) {
                const QJsonObject item = value.toObject();
                const QString name = item.value("name").toString();
                const QString type = item.value("type").toString();
                const QString fstype = item.value("fstype").toString();
                const QString mount = item.value("mountpoint").toString();
                const qint64 size = item.value("size").toVariant().toLongLong();
                const QString label = item.value("label").toString();
                const QJsonArray children = item.value("children").toArray();

                collect(children, name);

                // Containers (disks with partitions, LUKS, LVM) are not
                // browsable themselves; only their leaf filesystems are.
                if (name.isEmpty() || type == "loop" || !children.isEmpty())
                    continue;
                if (fstype.isEmpty() || fstype == "swap" || fstype == "crypto_LUKS"
                    || fstype == "LVM2_member" || fstype == "linux_raid_member"
                    || fstype == "zfs_member" || size <= 0)
                    continue;
                const QString device = (type == "crypt" || type == "lvm")
                    ? "/dev/mapper/" + name : "/dev/" + name;
                if (device == rootDevice || seenDevices.contains(device) || systemMount(mount))
                    continue;
                seenDevices.insert(device);

                QString shown = label;
                if (shown.isEmpty() && !mount.isEmpty())
                    shown = QFileInfo(mount).fileName();
                QString disk = item.value("pkname").toString();
                if (disk.isEmpty())
                    disk = parent;
                addVolume(shown, mount, device, size, fstype, disk,
                          item.value("rm").toBool());
            }
        };
        collect(document.object().value("blockdevices").toArray(), QString());
    }

    // lsblk is part of util-linux everywhere prom runs, but if it is missing
    // the mounted volumes are still worth showing.
    if (volumes.isEmpty()) {
        QSet<QString> seenDevices;
        const QList<QStorageInfo> storages = QStorageInfo::mountedVolumes();
        for (const QStorageInfo &storage : storages) {
            if (!storage.isValid() || !storage.isReady())
                continue;
            const QString device = storage.device();
            const QString mount = storage.rootPath();
            if (!device.startsWith("/dev/") || device.contains("/loop"))
                continue;
            if (device == rootDevice || systemMount(mount) || seenDevices.contains(device))
                continue;
            seenDevices.insert(device);
            QString label = storage.displayName();
            if (label.isEmpty() || label == device)
                label = QFileInfo(mount).fileName();
            addVolume(label, mount, device, storage.bytesTotal(), storage.fileSystemType(),
                      device, false);
        }
    }

    if (volumes != m_volumes) {
        m_volumes = volumes;
        emit volumesChanged();
    }
}

QString Backend::trashRoot() const
{
    const QString override = qEnvironmentVariable("PROM_TRASH_DIR");
    if (!override.isEmpty())
        return QDir::cleanPath(override);
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/Trash";
}

QString Backend::trashPath() const
{
    return trashRoot() + "/files";
}

bool Backend::inTrash() const
{
    const QString root = trashPath();
    return m_path == root || m_path.startsWith(root + "/");
}

QStringList Backend::defaultPlacePaths() const
{
    // The home folder is often a symlink, so compare real paths: otherwise a
    // hidden default would stay hidden after being added back.
    QStringList paths = {QDir::homePath(),
                         QStandardPaths::writableLocation(QStandardPaths::DesktopLocation),
                         QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation),
                         QStandardPaths::writableLocation(QStandardPaths::DownloadLocation),
                         QStandardPaths::writableLocation(QStandardPaths::PicturesLocation),
                         QStandardPaths::writableLocation(QStandardPaths::MusicLocation),
                         QStandardPaths::writableLocation(QStandardPaths::MoviesLocation),
                         "/"};
    for (QString &path : paths) {
        const QString canonical = QDir(path).canonicalPath();
        if (!canonical.isEmpty())
            path = canonical;
    }
    return paths;
}

void Backend::savePlaces()
{
    QSettings settings = promSettings();
    if (m_customPlaces.isEmpty())
        settings.remove("sidebar/custom");
    else
        settings.setValue("sidebar/custom", m_customPlaces);
    if (m_hiddenPlaces.isEmpty())
        settings.remove("sidebar/hidden");
    else
        settings.setValue("sidebar/hidden", m_hiddenPlaces);
    settings.sync();
}

bool Backend::isPlace(const QString &path) const
{
    const QString canonical = QDir(path).canonicalPath();
    if (canonical.isEmpty())
        return false;
    for (const QVariant &value : m_places) {
        const QString place = value.toMap().value("path").toString();
        if (place == canonical || QDir(place).canonicalPath() == canonical)
            return true;
    }
    return false;
}

void Backend::addPlace(const QString &path)
{
    const QString canonical = QDir(path).canonicalPath();
    if (canonical.isEmpty() || !QFileInfo(canonical).isDir()) {
        emit message(tr("Only folders can be added to the sidebar"), true);
        return;
    }
    if (isPlace(canonical)) {
        emit message(tr("This folder is already in the sidebar"), false);
        return;
    }

    if (defaultPlacePaths().contains(canonical))
        m_hiddenPlaces.removeAll(canonical);
    else
        m_customPlaces.append(canonical);

    savePlaces();
    refreshPlaces();
    emit message(tr("Added to the sidebar"), false);
}

void Backend::removePlace(const QString &path)
{
    const QString canonical = QDir(path).canonicalPath();
    if (canonical.isEmpty())
        return;

    if (defaultPlacePaths().contains(canonical)) {
        if (!m_hiddenPlaces.contains(canonical))
            m_hiddenPlaces.append(canonical);
    }
    m_customPlaces.removeAll(canonical);

    savePlaces();
    refreshPlaces();
    emit message(tr("Removed from the sidebar"), false);
}

void Backend::openVolume(const QString &path, const QString &device)
{
    if (!path.isEmpty() && QFileInfo(path).isDir()) {
        goTo(path);
        return;
    }
    if (device.isEmpty()) {
        emit message(tr("Could not mount the disk"), true);
        return;
    }

    emit message(tr("Mounting…"), false);
    auto *process = new QProcess(this);
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, device](int code, QProcess::ExitStatus status) {
        process->deleteLater();
        refreshVolumes();
        if (code == 0 && status == QProcess::NormalExit) {
            for (const QVariant &value : m_volumes) {
                const QVariantMap volume = value.toMap();
                if (volume.value("device").toString() != device)
                    continue;
                const QString mount = volume.value("path").toString();
                if (!mount.isEmpty() && QFileInfo(mount).isDir()) {
                    goTo(mount);
                    return;
                }
            }
        }
        emit message(tr("Could not mount the disk"), true);
    });
    process->start("udisksctl", {"mount", "-b", device});
}

void Backend::unmountVolume(const QString &path, const QString &device)
{
    if (device.isEmpty()) {
        emit message(tr("Could not unmount the disk"), true);
        return;
    }

    emit message(tr("Unmounting…"), false);
    auto *process = new QProcess(this);
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, path, device](int code, QProcess::ExitStatus status) {
        process->deleteLater();
        refreshVolumes();
        if (code != 0 || status != QProcess::NormalExit) {
            emit message(tr("Could not unmount the disk"), true);
            return;
        }
        // Leaving the view on a folder that no longer exists would show an
        // error on the next refresh, so step back home instead.
        if (!path.isEmpty() && (m_path == path || m_path.startsWith(path + "/")))
            goTo(QDir::homePath());
        emit message(tr("Disk unmounted"), false);
    });
    process->start("udisksctl", {"unmount", "-b", device});
}

void Backend::openInNewWindow(const QString &path)
{
    const QString target = path.isEmpty() ? m_path : path;
    if (!QFileInfo(target).isDir())
        return;
    QProcess::startDetached(QCoreApplication::applicationFilePath(), {"--new-window", target});
}

void Backend::copyPath(const QString &path)
{
    const QString target = path.isEmpty() ? m_path : path;
    if (target.isEmpty())
        return;
    QGuiApplication::clipboard()->setText(target);
    emit message(tr("Path copied"), false);
}

bool Backend::createLink(const QString &path)
{
    const QFileInfo info(path);
    if (!info.exists()) {
        emit message(tr("Could not create the link"), true);
        return false;
    }

    const QString destination = uniqueDestination(
        info.absolutePath(), tr("Link to %1").arg(info.fileName()), false);
    if (!QFile::link(info.absoluteFilePath(), destination)) {
        emit message(tr("Could not create the link"), true);
        return false;
    }

    m_pendingSelection = destination;
    reload();
    emit message(tr("Link created"), false);
    return true;
}

void Backend::openTerminal(const QString &path)
{
    const QString directory = path.isEmpty() ? m_path : path;
    QString program = QStandardPaths::findExecutable(qEnvironmentVariable("TERMINAL"));
    if (program.isEmpty()) {
        for (const auto *candidate : {"xdg-terminal-exec", "alacritty", "foot", "kitty",
                                      "ghostty", "gnome-terminal", "konsole", "xterm"}) {
            program = QStandardPaths::findExecutable(QString::fromLatin1(candidate));
            if (!program.isEmpty())
                break;
        }
    }
    if (program.isEmpty()) {
        emit message(tr("No terminal found"), true);
        return;
    }
    QProcess::startDetached(program, {}, directory);
}

void Backend::selectNone()
{
    applySelection({}, {});
}

// Rubber-band selection hands over every path the band touched. Only paths
// that still exist in the folder are kept, so a stale drag never resurrects
// an entry that was removed in the meantime.
void Backend::selectPaths(const QStringList &paths)
{
    QSet<QString> wanted(paths.begin(), paths.end());
    QSet<QString> found;
    QString current;
    for (const auto &entry : m_entries) {
        if (!wanted.contains(entry.path))
            continue;
        found.insert(entry.path);
        if (current.isEmpty())
            current = entry.path;
    }
    applySelection(found, current);
}

void Backend::invertSelection()
{
    QSet<QString> paths;
    QString current;
    for (const auto &entry : m_entries) {
        if (!m_selectedPaths.contains(entry.path)) {
            paths.insert(entry.path);
            if (current.isEmpty())
                current = entry.path;
        }
    }
    applySelection(paths, current);
}

void Backend::setSortAscending(bool ascending)
{
    if (ascending == m_sortAscending)
        return;
    m_sortAscending = ascending;
    emit sortChanged();
    std::sort(m_all.begin(), m_all.end(), [this](const Entry &a, const Entry &b) {
        return entryLess(a, b);
    });
    applyFilter();
}

QVariantMap Backend::propertiesFor(const QFileInfo &info, bool pending, qint64 size,
                                   int files, int folders) const
{
    QVariantMap map;
    map.insert("name", info.fileName().isEmpty() ? info.absoluteFilePath() : info.fileName());
    map.insert("path", info.absoluteFilePath());
    map.insert("isDir", info.isDir());
    map.insert("isLink", info.isSymLink());
    map.insert("suffix", info.suffix().toLower());
    map.insert("size", size);
    map.insert("sizeText", pending ? tr("Calculating…")
                                  : QLocale().formattedDataSize(size, 1,
                                                                QLocale::DataSizeTraditionalFormat));
    map.insert("files", files);
    map.insert("folders", folders);
    map.insert("location", info.absolutePath());
    map.insert("modified", QLocale().toString(info.lastModified(), QLocale::ShortFormat));
    map.insert("permissions", permissionsText(info.permissions()));
    map.insert("owner", info.owner());
    map.insert("group", info.group());
    map.insert("target", info.isSymLink() ? info.symLinkTarget() : QString());
    map.insert("type", info.isDir()
                   ? tr("Folder")
                   : (info.suffix().isEmpty() ? tr("File")
                                              : info.suffix().toUpper() + " " + tr("file")));
    map.insert("pending", pending);
    return map;
}

void Backend::loadProperties(const QString &path)
{
    const QFileInfo info(path);
    if (!info.exists())
        return;

    emit propertiesReady(propertiesFor(info, info.isDir(),
                                       info.isDir() ? 0 : info.size(), 0, 0));
    if (!info.isDir())
        return;

    // A folder can be huge, so its size is counted off the UI thread and the
    // dialog fills in when the answer arrives.
    QPointer<Backend> self(this);
    const QString target = info.absoluteFilePath();
    QThreadPool::globalInstance()->start(new SearchTask([self, target] {
        qint64 size = 0;
        int files = 0;
        int folders = 0;
        QDirIterator it(target,
                        QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System,
                        QDirIterator::Subdirectories);
        while (it.hasNext()) {
            it.next();
            const QFileInfo child = it.fileInfo();
            if (child.isDir())
                ++folders;
            else {
                ++files;
                size += child.size();
            }
        }

        QMetaObject::invokeMethod(self, [self, target, size, files, folders] {
            if (!self)
                return;
            const QFileInfo finished(target);
            if (!finished.exists())
                return;
            emit self->propertiesReady(
                self->propertiesFor(finished, false, size, files, folders));
        }, Qt::QueuedConnection);
    }));
}

void Backend::requestProperties(const QString &path)
{
    if (!path.isEmpty())
        emit showPropertiesRequested(path);
}

void Backend::deleteSelectionPermanently()
{
    const QStringList paths = selectedPathsOrCurrent();
    if (paths.isEmpty())
        return;

    int removed = 0;
    int failed = 0;
    for (const QString &path : paths) {
        // Never let a stray selection take the root or the home folder out.
        if (path.isEmpty() || path == "/" || path == QDir::homePath()) {
            ++failed;
            continue;
        }
        const QFileInfo info(path);
        const bool ok = info.isDir() && !info.isSymLink()
                        ? QDir(path).removeRecursively()
                        : QFile::remove(path);
        if (ok)
            ++removed;
        else
            ++failed;
    }

    reload();
    if (failed > 0)
        emit message(tr("%n items could not be deleted", "", failed), true);
    else
        emit message(tr("%n items deleted forever", "", removed), false);
}

void Backend::retranslate()
{
    updateCrumbs();
    refreshPlaces();
    updateCurrentInfo();
    emit statusChanged();
    emit selectionChanged();
    emit clipboardChanged();
    if (!m_entries.isEmpty())
        emit dataChanged(index(0), index(m_entries.size() - 1));
}

QString Backend::platformName() const
{
    // X11 reports scan codes shifted by eight compared to the evdev codes
    // Wayland uses, and the Qt Quick key fallback has to know which one it gets.
    return QGuiApplication::platformName();
}

QString Backend::fileUrl(const QString &path) const{
    return QUrl::fromLocalFile(path).toString();
}

QString Backend::homePath() const
{
    return QDir::homePath();
}

bool Backend::entryLess(const Entry &a, const Entry &b) const
{
    if (a.isDir != b.isDir)
        return a.isDir;
    int order = 0;
    // Folders always stay together and in name order; only files take the
    // chosen column, so size or date sorting never scatters the folders.
    if (!a.isDir) {
        if (m_sortField == "size") {
            if (a.size != b.size)
                order = a.size < b.size ? -1 : 1;
        } else if (m_sortField == "modified") {
            if (a.modified != b.modified)
                order = a.modified < b.modified ? -1 : 1;
        } else if (m_sortField == "type") {
            const int typeOrder = QString::compare(a.suffix, b.suffix, Qt::CaseInsensitive);
            if (typeOrder != 0)
                order = typeOrder;
        }
    }
    if (order == 0)
        order = m_collator.compare(a.name, b.name);
    if (order == 0)
        order = QString::compare(a.name, b.name);
    if (order == 0)
        order = QString::compare(a.path, b.path);
    return m_sortAscending ? order < 0 : order > 0;
}

QString Backend::uniqueDestination(const QString &directory, const QString &name, bool isDir) const
{
    QString base = name;
    QString extension;
    const int dot = name.lastIndexOf('.');
    if (!isDir && dot > 0) {
        base = name.left(dot);
        extension = name.mid(dot);
    }

    QString candidate = directory + "/" + name;
    int copy = 2;
    while (QFileInfo::exists(candidate)) {
        candidate = directory + "/" + base + " (" + QString::number(copy++) + ")" + extension;
    }
    return candidate;
}

bool Backend::copyEntry(const QString &source, const QString &destination)
{
    const QFileInfo info(source);
    if (info.isSymLink())
        return QFile::link(info.symLinkTarget(), destination);

    if (info.isDir()) {
        if (!QDir().mkpath(destination))
            return false;
        const QFileInfoList children = QDir(source).entryInfoList(
            QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
        for (const QFileInfo &child : children)
            if (!copyEntry(child.filePath(), destination + "/" + child.fileName()))
                return false;
        return true;
    }
    return QFile::copy(source, destination);
}

bool Backend::moveEntry(const QString &source, const QString &destination)
{
    const QFileInfo info(source);
    if (info.isDir()) {
        if (QDir().rename(source, destination))
            return true;
        if (!copyEntry(source, destination))
            return false;
        return QDir(source).removeRecursively();
    }
    if (QFile::rename(source, destination))
        return true;
    if (!QFile::copy(source, destination))
        return false;
    return QFile::remove(source);
}

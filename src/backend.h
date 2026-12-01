#pragma once

#include <QAbstractListModel>
#include <QCollator>
#include <QDateTime>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QObject>
#include <QSet>
#include <QSharedPointer>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <atomic>

// The file manager's state: the folder being shown, the sorted and filtered
// list of its entries, the selection, history, and the clipboard. QML only
// lays this out and forwards keys and clicks.
class Backend : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(QString platformName READ platformName CONSTANT)
    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    Q_PROPERTY(QString displayPath READ displayPath NOTIFY pathChanged)
    Q_PROPERTY(QString parentPath READ parentPath NOTIFY pathChanged)
    Q_PROPERTY(QVariantList breadcrumbs READ breadcrumbs NOTIFY crumbsChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(int currentRow READ currentRow NOTIFY selectionChanged)
    Q_PROPERTY(int selectedCount READ selectedCount NOTIFY selectionChanged)
    Q_PROPERTY(QVariantMap currentInfo READ currentInfo NOTIFY selectionChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY showHiddenChanged)
    Q_PROPERTY(QString filter READ filter WRITE setFilterText NOTIFY filterChanged)
    Q_PROPERTY(bool recursiveSearch READ recursiveSearch WRITE setRecursiveSearch NOTIFY recursiveSearchChanged)
    Q_PROPERTY(QString viewMode READ viewMode WRITE setViewMode NOTIFY viewModeChanged)
    Q_PROPERTY(QString sortField READ sortField NOTIFY sortChanged)
    Q_PROPERTY(bool sortAscending READ sortAscending NOTIFY sortChanged)
    Q_PROPERTY(bool canGoBack READ canGoBack NOTIFY pathChanged)
    Q_PROPERTY(bool canGoForward READ canGoForward NOTIFY pathChanged)
    Q_PROPERTY(QVariantList places READ places NOTIFY placesChanged)
    Q_PROPERTY(QVariantList volumes READ volumes NOTIFY volumesChanged)
    Q_PROPERTY(bool inTrash READ inTrash NOTIFY pathChanged)
    Q_PROPERTY(QString trashPath READ trashPath CONSTANT)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusChanged)
    Q_PROPERTY(QString selectionText READ selectionText NOTIFY statusChanged)
    Q_PROPERTY(QString clipboardText READ clipboardText NOTIFY clipboardChanged)
    Q_PROPERTY(int clipboardCount READ clipboardCount NOTIFY clipboardChanged)
    Q_PROPERTY(QString freeSpaceText READ freeSpaceText NOTIFY pathChanged)
    Q_PROPERTY(bool operationRunning READ operationRunning NOTIFY operationChanged)
    Q_PROPERTY(QString operationText READ operationText NOTIFY operationChanged)
    Q_PROPERTY(int operationProgress READ operationProgress NOTIFY operationChanged)

public:
    enum Roles {
        NameRole = Qt::UserRole + 1,
        PathRole,
        RelativeRole,
        IsDirRole,
        IsLinkRole,
        HiddenRole,
        SuffixRole,
        SizeTextRole,
        ModifiedTextRole,
        SelectedRole
    };

    explicit Backend(const QString &startPath = {}, QObject *parent = nullptr);
    ~Backend() override;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString path() const { return m_path; }
    QString displayPath() const;
    QString parentPath() const;
    QVariantList breadcrumbs() const { return m_crumbs; }
    int count() const { return m_entries.size(); }
    int currentRow() const;
    int selectedCount() const { return m_selectedPaths.size(); }
    QVariantMap currentInfo() const { return m_currentInfo; }
    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool show);
    QString filter() const { return m_filter; }
    void setFilterText(const QString &text);
    bool recursiveSearch() const { return m_recursiveSearch; }
    void setRecursiveSearch(bool on);
    QString viewMode() const { return m_viewMode; }
    void setViewMode(const QString &mode);
    QString sortField() const { return m_sortField; }
    bool sortAscending() const { return m_sortAscending; }
    bool canGoBack() const { return !m_back.isEmpty(); }
    bool canGoForward() const { return !m_forward.isEmpty(); }
    QString platformName() const;
    QVariantList places() const { return m_places; }
    QVariantList volumes() const { return m_volumes; }
    bool inTrash() const;
    QString trashPath() const;
    QString statusText() const;
    QString selectionText() const;
    QString clipboardText() const;
    int clipboardCount() const { return m_clipboard.size(); }
    QString freeSpaceText() const;
    bool operationRunning() const { return m_operationRunning; }
    QString operationText() const { return m_operationText; }
    int operationProgress() const { return m_operationProgress; }

    Q_INVOKABLE bool goTo(const QString &path);
    Q_INVOKABLE void goUp();
    Q_INVOKABLE void goBack();
    Q_INVOKABLE void goForward();
    Q_INVOKABLE void goHome();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void open(int row);
    Q_INVOKABLE QVariantList openWithApps(const QString &path) const;
    Q_INVOKABLE bool openWith(const QString &path, const QString &desktopFile);
    Q_INVOKABLE bool isDirectory(int row) const;
    Q_INVOKABLE QVariantList selectedUrls() const;
    Q_INVOKABLE void dropPaths(const QVariantList &paths, const QString &directory, bool move);
    Q_INVOKABLE void select(int row, bool toggle = false, bool range = false);
    Q_INVOKABLE void moveCurrent(int delta);
    Q_INVOKABLE void selectAll();
    Q_INVOKABLE void copySelection();
    Q_INVOKABLE void cutSelection();
    Q_INVOKABLE void paste();
    Q_INVOKABLE void pasteAsync();
    Q_INVOKABLE void dropPathsAsync(const QVariantList &paths, const QString &directory, bool move);
    Q_INVOKABLE void cancelOperation();
    Q_INVOKABLE bool setDefaultApp(const QString &path, const QString &desktopFile);
    Q_INVOKABLE void extractArchive(const QString &path);
    Q_INVOKABLE void compressSelection();
    Q_INVOKABLE QString createFolder(const QString &name);
    Q_INVOKABLE QString createFile(const QString &name);
    Q_INVOKABLE QString suggestedFileName(const QString &extension) const;
    Q_INVOKABLE QString renameCurrent(const QString &name);
    Q_INVOKABLE void trashSelection();
    Q_INVOKABLE void dropToTrash(const QVariantList &paths);
    Q_INVOKABLE void deletePermanently();
    Q_INVOKABLE void emptyTrash();
    Q_INVOKABLE void restoreSelection();
    Q_INVOKABLE void addPlace(const QString &path);
    Q_INVOKABLE void removePlace(const QString &path);
    Q_INVOKABLE bool isPlace(const QString &path) const;
    Q_INVOKABLE void openVolume(const QString &path, const QString &device);
    Q_INVOKABLE void unmountVolume(const QString &path, const QString &device);
    Q_INVOKABLE void refreshVolumes();
    Q_INVOKABLE void openInNewWindow(const QString &path);
    Q_INVOKABLE void copyPath(const QString &path);
    Q_INVOKABLE bool createLink(const QString &path);
    Q_INVOKABLE void openTerminal(const QString &path);
    Q_INVOKABLE void selectNone();
    Q_INVOKABLE void selectPaths(const QStringList &paths);
    Q_INVOKABLE void invertSelection();
    Q_INVOKABLE void setSortAscending(bool ascending);
    Q_INVOKABLE void loadProperties(const QString &path);
    Q_INVOKABLE void requestProperties(const QString &path);
    Q_INVOKABLE void deleteSelectionPermanently();
    Q_INVOKABLE void sortBy(const QString &field);
    Q_INVOKABLE void retranslate();
    Q_INVOKABLE QString fileUrl(const QString &path) const;
    Q_INVOKABLE QString homePath() const;

signals:
    void pathChanged();
    void crumbsChanged();
    void countChanged();
    void selectionChanged();
    void showHiddenChanged();
    void filterChanged();
    void recursiveSearchChanged();
    void viewModeChanged();
    void sortChanged();
    void placesChanged();
    void volumesChanged();
    void statusChanged();
    void clipboardChanged();
    void operationChanged();
    void propertiesReady(const QVariantMap &info);
    void showPropertiesRequested(const QString &path);
    void message(const QString &text, bool error);
    void openWithRequested(const QString &path);

private:
    struct Entry {
        QString name;
        QString path;
        QString relative;
        qint64 size = 0;
        QDateTime modified;
        QString suffix;
        bool isDir = false;
        bool isLink = false;
        bool hidden = false;
    };

    void reload();
    void startSearch();
    void refreshFilter();
    void trashPaths(const QStringList &paths);
    void applyFilter();
    void applySelection(const QSet<QString> &paths, const QString &current);
    void updateCurrentInfo();
    void updateCrumbs();
    void refreshPlaces();
    QString trashRoot() const;
    QStringList defaultPlacePaths() const;
    void savePlaces();
    void setPath(const QString &path);
    QStringList selectedPathsOrCurrent() const;
    QString uniqueDestination(const QString &directory, const QString &name, bool isDir) const;
    QString validateName(const QString &name) const;
    QVariantMap propertiesFor(const QFileInfo &info, bool pending, qint64 size,
                              int files, int folders) const;
    bool entryLess(const Entry &a, const Entry &b) const;
    void watchCurrentFolder();
    static bool copyEntry(const QString &source, const QString &destination);
    static bool moveEntry(const QString &source, const QString &destination);
    void startTransfer(const QStringList &sources, const QString &target, bool move, bool updateClipboard);
    void writeSystemClipboard(bool cut) const;
    QStringList clipboardSources(bool *cut) const;
    void setOperation(bool running, const QString &text, int progress);
    void finishTransfer(const QStringList &created, const QStringList &remaining, int failed,
                        bool cancelled, bool move, bool updateClipboard, const QString &target);

    QVector<Entry> m_all;
    QVector<Entry> m_entries;
    QVariantList m_places;
    QVariantList m_volumes;
    QVariantList m_crumbs;
    QVariantMap m_currentInfo;
    QString m_path;
    QString m_currentPath;
    QString m_pendingSelection;
    QString m_filter;
    QString m_sortField = "name";
    QStringList m_back;
    QStringList m_forward;
    QStringList m_clipboard;
    QSet<QString> m_selectedPaths;
    bool m_showHidden = false;
    bool m_sortAscending = true;
    bool m_cut = false;
    bool m_recursiveSearch = false;
    QString m_viewMode = "list";
    quint64 m_searchToken = 0;
    int m_restoreRow = -1;
    QCollator m_collator;
    QFileSystemWatcher m_watcher;
    QTimer m_watchDebounce;
    QTimer m_volumeTimer;
    QTimer m_searchTimer;
    QStringList m_customPlaces;
    QStringList m_hiddenPlaces;
    QString m_operationText;
    int m_operationProgress = 0;
    bool m_operationRunning = false;
    QSharedPointer<std::atomic_bool> m_cancelFlag;
};

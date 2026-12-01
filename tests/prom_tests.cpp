#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QUrl>
#include <QtTest>

#include "backend.h"
#include "theme.h"
#include "translator.h"

class PromTests : public QObject {
    Q_OBJECT

private slots:
    void listsFoldersFirstNameFirst()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkdir("Zeta");
        QDir(dir.path()).mkdir("alpha");
        write(dir.filePath("b.txt"), "22");
        write(dir.filePath("a.txt"), "1");

        Backend backend(dir.path());
        QCOMPARE(backend.rowCount(), 4);
        QCOMPARE(name(backend, 0), QString("alpha"));
        QCOMPARE(name(backend, 1), QString("Zeta"));
        QCOMPARE(name(backend, 2), QString("a.txt"));
        QCOMPARE(name(backend, 3), QString("b.txt"));
        QCOMPARE(backend.currentRow(), 0);
        QVERIFY(backend.data(backend.index(0), Backend::SelectedRole).toBool());
    }

    void sortsBySizeAndTogglesDirection()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkdir("folder");
        write(dir.filePath("small.txt"), "1");
        write(dir.filePath("large.txt"), "1234567890");

        Backend backend(dir.path());
        backend.sortBy("size");
        QCOMPARE(name(backend, 0), QString("folder"));
        QCOMPARE(name(backend, 1), QString("small.txt"));
        QCOMPARE(name(backend, 2), QString("large.txt"));

        backend.sortBy("size");
        QVERIFY(!backend.sortAscending());
        QCOMPARE(name(backend, 0), QString("folder"));
        QCOMPARE(name(backend, 1), QString("large.txt"));
        QCOMPARE(name(backend, 2), QString("small.txt"));
    }

    void navigatesAndKeepsHistory()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkdir("one");
        write(dir.filePath("one/file.txt"), "x");

        Backend backend(dir.path());
        const QString root = backend.path();
        QVERIFY(backend.goTo(dir.filePath("one")));
        QCOMPARE(backend.path(), QDir(dir.filePath("one")).canonicalPath());
        QVERIFY(backend.canGoBack());
        QCOMPARE(name(backend, 0), QString("file.txt"));

        backend.goBack();
        QCOMPARE(backend.path(), root);
        QVERIFY(backend.canGoForward());

        backend.goForward();
        QCOMPARE(backend.path(), QDir(dir.filePath("one")).canonicalPath());
    }

    void openingAFileSelectsItFromItsFolder()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkdir("sub");
        write(dir.filePath("sub/file.txt"), "hello");

        Backend backend(dir.path());
        QVERIFY(backend.goTo(dir.filePath("sub/file.txt")));
        QCOMPARE(backend.path(), QDir(dir.filePath("sub")).canonicalPath());
        QCOMPARE(backend.currentInfo().value("name").toString(), QString("file.txt"));
        QCOMPARE(backend.currentInfo().value("preview").toString(), QString("hello"));
    }

    void openWithListsOnlyFilesAndKnownApps()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkdir("folder");
        write(dir.filePath("note.txt"), "hello");

        Backend backend(dir.path());
        // A folder has no MIME type to hand to an application, and a path that
        // does not exist has nothing to open at all.
        QVERIFY(backend.openWithApps(dir.filePath("folder")).isEmpty());
        QVERIFY(backend.openWithApps(dir.filePath("missing.txt")).isEmpty());

        QSignalSpy messages(&backend, &Backend::message);
        QVERIFY(!backend.openWith(dir.filePath("note.txt"), dir.filePath("missing.desktop")));
        QCOMPARE(messages.count(), 1);
        QCOMPARE(messages.first().at(1).toBool(), true);
    }

    void refusesMissingFolders()
    {
        QTemporaryDir dir;
        Backend backend(dir.path());
        QSignalSpy messages(&backend, &Backend::message);

        QVERIFY(!backend.goTo(dir.filePath("nope")));
        QCOMPARE(messages.count(), 1);
        QCOMPARE(messages.first().at(1).toBool(), true);
        QCOMPARE(backend.path(), QDir(dir.path()).canonicalPath());
    }

    void hidesDotFilesUntilAsked()
    {
        QTemporaryDir dir;
        write(dir.filePath(".hidden"), "x");
        write(dir.filePath("visible.txt"), "x");

        Backend backend(dir.path());
        QCOMPARE(backend.count(), 1);
        QVERIFY(!backend.showHidden());

        backend.setShowHidden(true);
        QCOMPARE(backend.count(), 2);
    }

    void filtersTheCurrentFolder()
    {
        QTemporaryDir dir;
        write(dir.filePath("one.txt"), "x");
        write(dir.filePath("two.txt"), "x");
        write(dir.filePath("three.md"), "x");

        Backend backend(dir.path());
        backend.setFilterText("t");
        QCOMPARE(backend.count(), 3);
        backend.setFilterText("txt");
        QCOMPARE(backend.count(), 2);
        QCOMPARE(backend.statusText(), QString("2 of 3"));
        backend.setFilterText("");
        QCOMPARE(backend.count(), 3);
    }

    void selectsRangesAndToggles()
    {
        QTemporaryDir dir;
        write(dir.filePath("a"), "x");
        write(dir.filePath("b"), "x");
        write(dir.filePath("c"), "x");

        Backend backend(dir.path());
        backend.select(2);
        QCOMPARE(backend.currentRow(), 2);
        QCOMPARE(backend.selectedCount(), 1);

        backend.select(0, false, true);
        QCOMPARE(backend.selectedCount(), 3);
        QVERIFY(backend.data(backend.index(2), Backend::SelectedRole).toBool());

        backend.select(1, true);
        QCOMPARE(backend.selectedCount(), 2);
        QVERIFY(!backend.data(backend.index(1), Backend::SelectedRole).toBool());

        backend.selectAll();
        QCOMPARE(backend.selectedCount(), 3);
        QCOMPARE(backend.selectionText().left(8), QString("3 select"));
    }

    void createsAndRenamesWithoutOverwriting()
    {
        QTemporaryDir dir;
        Backend backend(dir.path());
        QSignalSpy messages(&backend, &Backend::message);

        QCOMPARE(backend.createFolder("Проекты"), QString());
        QVERIFY(QFileInfo(dir.filePath("Проекты")).isDir());
        QCOMPARE(backend.currentInfo().value("name").toString(), QString("Проекты"));

        QVERIFY(!backend.createFolder("Проекты").isEmpty());
        QVERIFY(!backend.createFolder("").isEmpty());
        QVERIFY(!backend.createFolder("a/b").isEmpty());

        write(dir.filePath("existing.txt"), "x");
        QVERIFY(!backend.renameCurrent("existing.txt").isEmpty());

        QCOMPARE(backend.renameCurrent("Проекты 2"), QString());
        QVERIFY(QFileInfo(dir.filePath("Проекты 2")).isDir());
        QVERIFY(!QFileInfo::exists(dir.filePath("Проекты")));
        QCOMPARE(backend.currentInfo().value("name").toString(), QString("Проекты 2"));

        QCOMPARE(backend.suggestedFileName(".md"), QString("New file.md"));
        QCOMPARE(backend.createFile("заметки.md"), QString());
        QVERIFY(QFileInfo(dir.filePath("заметки.md")).isFile());
        QCOMPARE(backend.currentInfo().value("name").toString(), QString("заметки.md"));

        QVERIFY(!backend.createFile("заметки.md").isEmpty());
        QVERIFY(!backend.createFile("").isEmpty());
        QVERIFY(!backend.createFile("a/b").isEmpty());

        QCOMPARE(backend.createFile("New file.md"), QString());
        QCOMPARE(backend.suggestedFileName(".md"), QString("New file 2.md"));
        QCOMPARE(messages.count(), 0);
    }

    void copiesAndPastesWithNewNames()
    {
        QTemporaryDir dir;
        write(dir.filePath("note.txt"), "hello");
        QDir(dir.path()).mkdir("dest");

        Backend backend(dir.path());
        backend.select(rowOf(backend, "note.txt"));
        backend.copySelection();
        QCOMPARE(backend.clipboardCount(), 1);
        QCOMPARE(backend.clipboardText(), QString("1 copied"));

        QVERIFY(backend.goTo(dir.filePath("dest")));
        backend.paste();
        QVERIFY(QFileInfo::exists(dir.filePath("dest/note.txt")));
        QCOMPARE(read(dir.filePath("dest/note.txt")), QByteArray("hello"));
        QCOMPARE(backend.currentInfo().value("name").toString(), QString("note.txt"));

        backend.paste();
        QVERIFY(QFileInfo::exists(dir.filePath("dest/note (2).txt")));
        QCOMPARE(backend.clipboardCount(), 1);
    }

    void cutsAndMovesFiles()
    {
        QTemporaryDir dir;
        write(dir.filePath("move.txt"), "move me");
        QDir(dir.path()).mkdir("dest");

        Backend backend(dir.path());
        backend.select(rowOf(backend, "move.txt"));
        backend.cutSelection();
        QVERIFY(backend.clipboardCount() == 1);

        QVERIFY(backend.goTo(dir.filePath("dest")));
        backend.paste();
        QVERIFY(!QFileInfo::exists(dir.filePath("move.txt")));
        QVERIFY(QFileInfo::exists(dir.filePath("dest/move.txt")));
        QCOMPARE(backend.clipboardCount(), 0);
    }

    void copyCollisionKeepsBothFiles()
    {
        QTemporaryDir dir;
        write(dir.filePath("a.txt"), "one");
        write(dir.filePath("a (2).txt"), "two");
        write(dir.filePath("a.md"), "md");

        Backend backend(dir.path());
        backend.select(rowOf(backend, "a.txt"));
        backend.copySelection();
        backend.paste();

        QVERIFY(QFileInfo::exists(dir.filePath("a (3).txt")));
        QCOMPARE(read(dir.filePath("a (3).txt")), QByteArray("one"));
        QCOMPARE(read(dir.filePath("a.txt")), QByteArray("one"));
        QCOMPARE(read(dir.filePath("a (2).txt")), QByteArray("two"));
    }

    void asyncPasteReportsAndFinishes()
    {
        QTemporaryDir dir;
        write(dir.filePath("note.txt"), "hello");

        Backend backend(dir.path());
        backend.select(rowOf(backend, "note.txt"));
        backend.copySelection();

        QSignalSpy operations(&backend, &Backend::operationChanged);
        backend.pasteAsync();
        QTRY_VERIFY_WITH_TIMEOUT(!backend.operationRunning(), 5000);
        QVERIFY(operations.count() > 0);
        QVERIFY(QFileInfo::exists(dir.filePath("note (2).txt")));
        QCOMPARE(read(dir.filePath("note (2).txt")), QByteArray("hello"));
        QCOMPARE(backend.clipboardCount(), 1);
    }

    void dropCopiesAndMovesIntoTarget()
    {
        QTemporaryDir dir;
        write(dir.filePath("drag.txt"), "drag me");
        write(dir.filePath("move.txt"), "move me");
        QDir(dir.path()).mkdir("dest");

        Backend backend(dir.path());
        QSignalSpy messages(&backend, &Backend::message);
        const QString dest = dir.filePath("dest");

        backend.dropPaths({QUrl::fromLocalFile(dir.filePath("drag.txt")).toString()}, dest, false);
        QVERIFY(QFileInfo::exists(dest + "/drag.txt"));
        QCOMPARE(read(dest + "/drag.txt"), QByteArray("drag me"));
        QCOMPARE(messages.count(), 1);
        QCOMPARE(messages.last().at(1).toBool(), false);

        backend.dropPaths({QUrl::fromLocalFile(dir.filePath("move.txt")).toString()}, dest, true);
        QVERIFY(!QFileInfo::exists(dir.filePath("move.txt")));
        QVERIFY(QFileInfo::exists(dest + "/move.txt"));

        // Dropping the same file again never overwrites the existing copy.
        backend.dropPaths({QUrl::fromLocalFile(dir.filePath("drag.txt")).toString()}, dest, false);
        QVERIFY(QFileInfo::exists(dest + "/drag (2).txt"));
        QCOMPARE(read(dest + "/drag.txt"), QByteArray("drag me"));
    }

    void dropRefusesAFolderIntoItself()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkdir("outer");
        QDir(dir.path()).mkdir("outer/inner");

        Backend backend(dir.path());
        QSignalSpy messages(&backend, &Backend::message);

        backend.dropPaths({QUrl::fromLocalFile(dir.filePath("outer")).toString()},
                          dir.filePath("outer/inner"), true);
        QCOMPARE(messages.count(), 1);
        QCOMPARE(messages.last().at(1).toBool(), true);
        QVERIFY(!QFileInfo::exists(dir.filePath("outer/inner/outer")));
    }

    void droppingOntoTrashMovesFilesThere()
    {
        QTemporaryDir data;
        const QByteArray oldData = qgetenv("XDG_DATA_HOME");
        qputenv("XDG_DATA_HOME", data.path().toUtf8());

        {
            QTemporaryDir work;
            write(work.filePath("trashme.txt"), "x");

            Backend backend(work.path());
            QSignalSpy messages(&backend, &Backend::message);
            backend.dropToTrash({QUrl::fromLocalFile(work.filePath("trashme.txt")).toString()});

            QVERIFY(!QFileInfo::exists(work.filePath("trashme.txt")));
            QVERIFY(QFileInfo::exists(data.path() + "/Trash/files/trashme.txt"));
            QCOMPARE(messages.count(), 1);
            QCOMPARE(messages.last().at(1).toBool(), false);
        }

        if (oldData.isEmpty())
            qunsetenv("XDG_DATA_HOME");
        else
            qputenv("XDG_DATA_HOME", oldData);
    }

    void binaryFilesHaveNoPreview()
    {
        QTemporaryDir dir;
        write(dir.filePath("data.bin"), QByteArray("abc\0def", 7));

        Backend backend(dir.path());
        backend.select(rowOf(backend, "data.bin"));
        QCOMPARE(backend.currentInfo().value("preview").toString(), QString());
        QCOMPARE(backend.currentInfo().value("isImage").toBool(), false);
    }

    void breadcrumbsLeadToTheCurrentFolder()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkdir("one");
        QDir(dir.path()).mkdir("one/two");

        Backend backend(dir.path());
        QVERIFY(backend.goTo(dir.filePath("one/two")));
        const QVariantList crumbs = backend.breadcrumbs();
        QVERIFY(crumbs.size() >= 2);
        QCOMPARE(crumbs.first().toMap().value("path").toString(), QString("/"));
        QCOMPARE(crumbs.last().toMap().value("path").toString(), backend.path());
    }

    void themeFollowsPaletteAndFallsBackFromLight()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        write(dir.filePath("theme/colors.toml"),
              "accent = \"#112233\"\nbackground = \"#101020\"\nforeground = \"#eeeeee\"\n"
              "red = \"#ff0000\"\n");

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#112233"));
        QCOMPARE(theme.accentForeground(), QString("white"));
        QCOMPARE(theme.background(), QString("#101020"));
        QCOMPARE(theme.foreground(), QString("#eeeeee"));
        QCOMPARE(theme.danger(), QString("#ff0000"));
        QCOMPARE(theme.radius(), 0);

        QTemporaryDir light;
        QDir(light.path()).mkpath("theme");
        write(light.filePath("theme/colors.toml"), "background = \"#ffffff\"\nforeground = \"#111111\"\n");
        Theme lightTheme(light.path());
        QCOMPARE(lightTheme.background(), QString("#0e0e10"));
        QCOMPARE(lightTheme.foreground(), QString("#e6e6ea"));
    }

    void themeFollowsHyprlandRounding()
    {
        QTemporaryDir dir;
        const QString response = dir.filePath("response.json"), command = dir.filePath("hyprctl");
        write(command, "#!/bin/sh\ncat '" + response.toUtf8() + "'\n");
        QVERIFY(QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        write(response, "{\"int\":0}");

        Theme theme(dir.path(), nullptr, command);
        QCOMPARE(theme.radius(), 0);
        write(response, "{\"int\":6}");
        QTRY_COMPARE(theme.radius(), 6);
    }

    void translatorFallsBackToEnglish()
    {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile()
    {
        QTemporaryDir dir;
        write(dir.path() + "/language", "pt-BR\n");
        write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})");
        write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})");

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorPicksRussianPluralForms()
    {
        QTemporaryDir dir;
        write(dir.path() + "/language", "ru\n");
        write(dir.path() + "/en.json", R"({"%n bytes": {"one": "%n byte", "other": "%n bytes"}})");
        write(dir.path() + "/ru.json",
              R"({"%n bytes": {"one": "%n байт", "few": "%n байта", "many": "%n байтов", "other": "%n байта"}})");

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Backend", "%n bytes", nullptr, 1), QString("%n байт"));
        QCOMPARE(translator.translate("Backend", "%n bytes", nullptr, 22), QString("%n байта"));
        QCOMPARE(translator.translate("Backend", "%n bytes", nullptr, 25), QString("%n байтов"));
        QCOMPARE(Translator::pluralCategory("ar", 11), QString("many"));
        QCOMPARE(Translator::pluralCategory("ja", 1), QString("other"));
    }

    void permanentlyDeletesAndEmptiesOnlyInTrash()
    {
        QTemporaryDir trash;
        qputenv("PROM_TRASH_DIR", trash.path().toUtf8());
        QTemporaryDir work;
        write(work.filePath("keep.txt"), "x");

        Backend backend(work.path());
        QVERIFY(!backend.inTrash());
        QCOMPARE(backend.trashPath(), trash.path() + "/files");

        QSignalSpy messages(&backend, &Backend::message);
        backend.deletePermanently();
        QVERIFY(QFileInfo::exists(work.filePath("keep.txt")));
        QVERIFY(!messages.isEmpty());

        const QString files = backend.trashPath();
        QDir().mkpath(files + "/old");
        QDir().mkpath(trash.path() + "/info");
        write(files + "/gone.txt", "bye");
        write(files + "/old/inner.txt", "x");
        write(trash.path() + "/info/gone.txt.trashinfo", "x");
        write(trash.path() + "/info/old.trashinfo", "x");
        write(trash.path() + "/info/orphan.trashinfo", "x");

        QVERIFY(backend.goTo(files));
        QVERIFY(backend.inTrash());
        QCOMPARE(backend.rowCount(), 2);
        backend.select(rowOf(backend, "gone.txt"));
        QCOMPARE(backend.currentInfo().value("name").toString(), QString("gone.txt"));

        backend.deletePermanently();
        QVERIFY(!QFileInfo::exists(files + "/gone.txt"));
        QVERIFY(!QFileInfo::exists(trash.path() + "/info/gone.txt.trashinfo"));
        QVERIFY(QFileInfo::exists(files + "/old"));
        QCOMPARE(backend.rowCount(), 1);

        backend.emptyTrash();
        QVERIFY(!QFileInfo::exists(files + "/old"));
        QVERIFY(!QFileInfo::exists(trash.path() + "/info/old.trashinfo"));
        QVERIFY(!QFileInfo::exists(trash.path() + "/info/orphan.trashinfo"));
        QCOMPARE(backend.rowCount(), 0);

        qunsetenv("PROM_TRASH_DIR");
    }

    void restoresTrashItemsToTheirOriginalFolder()
    {
        QTemporaryDir trash;
        qputenv("PROM_TRASH_DIR", trash.path().toUtf8());
        QTemporaryDir work;

        const QString files = trash.path() + "/files";
        QDir().mkpath(files);
        QDir().mkpath(trash.path() + "/info");
        write(files + "/restored.txt", "back");
        write(trash.path() + "/info/restored.txt.trashinfo",
              (QStringLiteral("[Trash Info]\nPath=")
               + QString::fromLatin1(QUrl::toPercentEncoding(work.filePath("restored.txt")))
               + QStringLiteral("\nDeletionDate=2026-01-01T00:00:00\n")).toUtf8());

        Backend backend(work.path());
        QVERIFY(backend.goTo(files));
        QVERIFY(backend.inTrash());
        QCOMPARE(backend.rowCount(), 1);
        backend.select(0);
        backend.restoreSelection();

        QVERIFY(QFileInfo::exists(work.filePath("restored.txt")));
        QVERIFY(!QFileInfo::exists(files + "/restored.txt"));
        QVERIFY(!QFileInfo::exists(trash.path() + "/info/restored.txt.trashinfo"));
        QCOMPARE(backend.rowCount(), 0);

        qunsetenv("PROM_TRASH_DIR");
    }

    void remembersSidebarPlaces()
    {
        QTemporaryDir settingsDir;
        qputenv("PROM_SETTINGS_DIR", settingsDir.path().toUtf8());
        QTemporaryDir work;
        QDir(work.path()).mkdir("Pinned");
        const QString pinned = QDir(work.filePath("Pinned")).canonicalPath();

        {
            Backend backend(work.path());
            QVERIFY(!backend.isPlace(pinned));
            backend.addPlace(work.filePath("Pinned"));
            QVERIFY(backend.isPlace(pinned));
            backend.addPlace(pinned);
            QVERIFY(backend.isPlace(pinned));
        }

        {
            Backend backend(work.path());
            QVERIFY(backend.isPlace(pinned));
            backend.removePlace(pinned);
            QVERIFY(!backend.isPlace(pinned));
        }

        {
            Backend backend(work.path());
            QVERIFY(!backend.isPlace(pinned));

            const QString home = QDir::homePath();
            QVERIFY(backend.isPlace(home));
            backend.removePlace(home);
            QVERIFY(!backend.isPlace(home));
            backend.addPlace(home);
            QVERIFY(backend.isPlace(home));
        }

        qunsetenv("PROM_SETTINGS_DIR");
    }

private:
    static void write(const QString &path, const QByteArray &contents)
    {
        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        QCOMPARE(file.write(contents), qint64(contents.size()));
        file.close();
    }

    static QByteArray read(const QString &path)
    {
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly))
            return {};
        return file.readAll();
    }

    static QString name(const Backend &backend, int row)
    {
        return backend.data(backend.index(row), Backend::NameRole).toString();
    }

    static int rowOf(const Backend &backend, const QString &name)
    {
        for (int row = 0; row < backend.rowCount(); ++row)
            if (backend.data(backend.index(row), Backend::NameRole).toString() == name)
                return row;
        return -1;
    }
};

QTEST_MAIN(PromTests)
#include "prom_tests.moc"

#include "filemanager1.h"

#include "backend.h"

#include <QDBusConnection>
#include <QQuickWindow>
#include <QUrl>

namespace {

QStringList localPaths(const QStringList &uris)
{
    QStringList paths;
    for (const QString &uri : uris) {
        const QUrl url(uri);
        if (url.isLocalFile())
            paths.append(url.toLocalFile());
        else if (!uri.contains(':'))
            paths.append(uri);
    }
    paths.removeDuplicates();
    return paths;
}

} // namespace

PromInstance::PromInstance(QObject *parent)
    : QObject(parent)
{
}

bool PromInstance::registerService()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return false;
    if (!bus.registerObject("/org/prom/Instance", this,
                            QDBusConnection::ExportAllSlots))
        return false;
    return bus.registerService("org.prom.Instance");
}

void PromInstance::Open(const QStringList &paths, bool select)
{
    Q_UNUSED(select)
    if (m_backend && !paths.isEmpty()) {
        m_backend->goTo(paths.first());
        if (paths.size() > 1)
            m_backend->selectPaths(paths);
    }
    raiseWindow();
}

void PromInstance::raiseWindow()
{
    if (!m_window)
        return;
    m_window->show();
    m_window->raise();
    m_window->requestActivate();
}

FileManager1::FileManager1(QObject *parent)
    : QObject(parent)
{
}

bool FileManager1::registerService()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return false;
    if (!bus.registerObject("/org/freedesktop/FileManager1", this,
                            QDBusConnection::ExportAllSlots))
        return false;
    return bus.registerService("org.freedesktop.FileManager1");
}

void FileManager1::ShowItems(const QStringList &uris, const QString &startupId)
{
    Q_UNUSED(startupId)
    openItems(uris, false);
}

void FileManager1::ShowFolders(const QStringList &uris, const QString &startupId)
{
    Q_UNUSED(startupId)
    const QStringList paths = localPaths(uris);
    if (m_backend && !paths.isEmpty())
        m_backend->goTo(paths.first());
    raiseWindow();
}

void FileManager1::ShowItemProperties(const QStringList &uris, const QString &startupId)
{
    Q_UNUSED(startupId)
    openItems(uris, true);
}

void FileManager1::openItems(const QStringList &uris, bool properties)
{
    const QStringList paths = localPaths(uris);
    if (paths.isEmpty()) {
        raiseWindow();
        return;
    }
    if (m_backend) {
        m_backend->goTo(paths.first());
        if (paths.size() > 1)
            m_backend->selectPaths(paths);
        if (properties)
            m_backend->requestProperties(paths.first());
    }
    raiseWindow();
}

void FileManager1::raiseWindow()
{
    if (!m_window)
        return;
    m_window->show();
    m_window->raise();
    m_window->requestActivate();
}

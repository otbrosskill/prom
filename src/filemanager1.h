#pragma once

#include <QDBusContext>
#include <QObject>
#include <QPointer>
#include <QQuickWindow>

#include "backend.h"

// The private single-instance endpoint. A second launch forwards its path here
// and exits, so prom behaves like one application instead of a pile of windows.
class PromInstance : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.prom.Instance")
public:
    explicit PromInstance(QObject *parent = nullptr);

    void setBackend(Backend *backend) { m_backend = backend; }
    void setWindow(QQuickWindow *window) { m_window = window; }
    bool registerService();

public slots:
    void Open(const QStringList &paths, bool select);

private:
    void raiseWindow();

    QPointer<Backend> m_backend;
    QPointer<QQuickWindow> m_window;
};

// org.freedesktop.FileManager1, the standard interface browsers and IDEs call
// for "Show in folder". The primary prom instance owns it and navigates its
// own window instead of spawning another process.
class FileManager1 : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.FileManager1")
public:
    explicit FileManager1(QObject *parent = nullptr);

    void setBackend(Backend *backend) { m_backend = backend; }
    void setWindow(QQuickWindow *window) { m_window = window; }
    bool registerService();

public slots:
    void ShowItems(const QStringList &uris, const QString &startupId);
    void ShowFolders(const QStringList &uris, const QString &startupId);
    void ShowItemProperties(const QStringList &uris, const QString &startupId);

private:
    void openItems(const QStringList &uris, bool properties);
    void raiseWindow();

    QPointer<Backend> m_backend;
    QPointer<QQuickWindow> m_window;
};

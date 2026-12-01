#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QTimer>

// Follows the Omarchy accent, background, and palette live, and asks Hyprland
// for the window rounding so every panel and dialog matches the desktop.
class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString accent READ accent NOTIFY changed)
    Q_PROPERTY(QString accentForeground READ accentForeground NOTIFY changed)
    Q_PROPERTY(QString background READ background NOTIFY changed)
    Q_PROPERTY(QString darkerBackground READ darkerBackground NOTIFY changed)
    Q_PROPERTY(QString darkBackground READ darkBackground NOTIFY changed)
    Q_PROPERTY(QString lighterBackground READ lighterBackground NOTIFY changed)
    Q_PROPERTY(QString selection READ selection NOTIFY changed)
    Q_PROPERTY(QString foreground READ foreground NOTIFY changed)
    Q_PROPERTY(QString brightForeground READ brightForeground NOTIFY changed)
    Q_PROPERTY(QString muted READ muted NOTIFY changed)
    Q_PROPERTY(QString danger READ danger NOTIFY changed)
    Q_PROPERTY(QString blue READ blue NOTIFY changed)
    Q_PROPERTY(QString green READ green NOTIFY changed)
    Q_PROPERTY(QString yellow READ yellow NOTIFY changed)
    Q_PROPERTY(QString orange READ orange NOTIFY changed)
    Q_PROPERTY(QString magenta READ magenta NOTIFY changed)
    Q_PROPERTY(QString cyan READ cyan NOTIFY changed)
    Q_PROPERTY(int radius READ radius NOTIFY changed)

public:
    explicit Theme(const QString &currentDirectory = {}, QObject *parent = nullptr, const QString &hyprctl = {});
    ~Theme() override;

    QString accent() const { return m_accent; }
    QString accentForeground() const;
    QString background() const { return m_background; }
    QString darkerBackground() const { return m_darkerBackground; }
    QString darkBackground() const { return m_darkBackground; }
    QString lighterBackground() const { return m_lighterBackground; }
    QString selection() const { return m_selection; }
    QString foreground() const { return m_foreground; }
    QString brightForeground() const { return m_brightForeground; }
    QString muted() const { return m_muted; }
    QString danger() const { return m_danger; }
    QString blue() const { return m_blue; }
    QString green() const { return m_green; }
    QString yellow() const { return m_yellow; }
    QString orange() const { return m_orange; }
    QString magenta() const { return m_magenta; }
    QString cyan() const { return m_cyan; }
    int radius() const { return m_radius; }

    static QString readAccent(const QString &path);
    static QString readValue(const QString &path, const QString &key, const QString &fallback);

signals:
    void changed();

private:
    void reload();
    void refreshRounding();

    QString m_directory;
    QString m_accent = "#FFD60A";
    QString m_background = "#0e0e10";
    QString m_darkerBackground = "#08080a";
    QString m_darkBackground = "#141418";
    QString m_lighterBackground = "#1e1e24";
    QString m_selection = "#26262e";
    QString m_foreground = "#e6e6ea";
    QString m_brightForeground = "#ffffff";
    QString m_muted = "#7b7b86";
    QString m_danger = "#f7768e";
    QString m_blue = "#7aa2f7";
    QString m_green = "#9ece6a";
    QString m_yellow = "#e0af68";
    QString m_orange = "#ff9e64";
    QString m_magenta = "#bb9af7";
    QString m_cyan = "#7dcfff";
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QString m_hyprctl;
    int m_radius = 0;
    QProcess m_roundingProcess;
    QTimer m_roundingPoll, m_roundingTimeout;
};

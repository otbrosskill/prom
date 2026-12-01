// Theme watching follows Omacut (MIT, David Heinemeier Hansson).
#include "theme.h"

#include <QColor>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStandardPaths>
#include <cmath>

Theme::Theme(const QString &directory, QObject *parent, const QString &hyprctl)
    : QObject(parent),
      m_directory(directory.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current" : directory) {
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(80);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, &Theme::reload);

    // Corners follow Hyprland's effective rounding, which themes and personal
    // overrides can both set, so ask hyprctl rather than reading its config.
    // Without Hyprland the corners stay sharp, like Omarchy's default.
    m_hyprctl = !hyprctl.isEmpty() ? hyprctl
              : directory.isEmpty() && !qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE")
                  ? QStandardPaths::findExecutable("hyprctl") : QString();
    m_roundingTimeout.setSingleShot(true);
    m_roundingTimeout.setInterval(500);
    connect(&m_roundingTimeout, &QTimer::timeout, &m_roundingProcess, &QProcess::kill);
    connect(&m_roundingProcess, &QProcess::errorOccurred, this, [this] { m_roundingTimeout.stop(); });
    connect(&m_roundingProcess, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_roundingTimeout.stop();
        const auto value = QJsonDocument::fromJson(m_roundingProcess.readAllStandardOutput()).object().value("int");
        if (code != 0 || status != QProcess::NormalExit || !value.isDouble() || value.toInt(-1) < 0)
            return;
        if (value.toInt() != m_radius) {
            m_radius = value.toInt();
            emit changed();
        }
    });
    m_roundingPoll.setInterval(1000);
    connect(&m_roundingPoll, &QTimer::timeout, this, &Theme::refreshRounding);
    if (!m_hyprctl.isEmpty())
        m_roundingPoll.start();
    reload();
}

Theme::~Theme() {
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingProcess.kill();
        m_roundingProcess.waitForFinished(1000);
    }
}

void Theme::refreshRounding() {
    if (m_hyprctl.isEmpty() || m_roundingProcess.state() != QProcess::NotRunning)
        return;
    m_roundingProcess.start(m_hyprctl, {"-j", "getoption", "decoration:rounding"});
    m_roundingTimeout.start();
}

QString Theme::readValue(const QString &path, const QString &key, const QString &fallback) {
    QFile file(path);
    if (file.open(QIODevice::ReadOnly)) {
        const auto expression = QRegularExpression(
            QStringLiteral(R"re(^\s*%1\s*=\s*["'](#[0-9a-fA-F]{6})["'])re").arg(QRegularExpression::escape(key)),
            QRegularExpression::MultilineOption);
        const auto match = expression.match(QString::fromUtf8(file.readAll()));
        if (match.hasMatch())
            return match.captured(1);
    }
    return fallback;
}

QString Theme::readAccent(const QString &path) {
    return readValue(path, "accent", "#FFD60A");
}

// Black or white, whichever reads on the accent (WCAG relative luminance).
QString Theme::accentForeground() const {
    const QColor c(m_accent);
    auto linear = [](double v) { return v <= .04045 ? v / 12.92 : std::pow((v + .055) / 1.055, 2.4); };
    const double luminance = .2126 * linear(c.redF()) + .7152 * linear(c.greenF()) + .0722 * linear(c.blueF());
    return luminance > .179 ? "black" : "white";
}

void Theme::reload() {
    refreshRounding();
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);

    // A theme switch replaces symlinks and files, so watch the parents too and
    // re-arm after every change. Watching the nearest existing ancestor means
    // installing Omarchy later works without restarting the app.
    QString ancestor = m_directory;
    while (!QFileInfo::exists(ancestor) && ancestor != "/")
        ancestor = QFileInfo(ancestor).absolutePath();
    QStringList candidates{ancestor, QFileInfo(ancestor).absolutePath(), m_directory,
                           m_directory + "/theme", m_directory + "/theme/colors.toml"};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    const QString colors = m_directory + "/theme/colors.toml";
    QString accent = readValue(colors, "accent", "#FFD60A");
    QString background = readValue(colors, "background", "#0e0e10");
    QString darkerBackground = readValue(colors, "darker_background", "#08080a");
    QString darkBackground = readValue(colors, "dark_background", "#141418");
    QString lighterBackground = readValue(colors, "lighter_background", "#1e1e24");
    QString selection = readValue(colors, "selection", "#26262e");
    QString foreground = readValue(colors, "foreground", "#e6e6ea");
    QString brightForeground = readValue(colors, "bright_foreground", "#ffffff");
    QString muted = readValue(colors, "dark_foreground", "#7b7b86");
    QString danger = readValue(colors, "red", "#f7768e");
    QString blue = readValue(colors, "blue", "#7aa2f7");
    QString green = readValue(colors, "green", "#9ece6a");
    QString yellow = readValue(colors, "yellow", "#e0af68");
    QString orange = readValue(colors, "orange", "#ff9e64");
    QString magenta = readValue(colors, "magenta", "#bb9af7");
    QString cyan = readValue(colors, "cyan", "#7dcfff");

    // A light theme would make this dark, accent-driven window unreadable, so
    // keep the neutral dark backdrop and only take the palette from it.
    if (QColor(background).lightnessF() >= .5) {
        background = "#0e0e10";
        darkerBackground = "#08080a";
        darkBackground = "#141418";
        lighterBackground = "#1e1e24";
        selection = "#26262e";
        foreground = "#e6e6ea";
        brightForeground = "#ffffff";
        muted = "#7b7b86";
    }

    const bool changed = accent != m_accent || background != m_background
        || darkerBackground != m_darkerBackground || darkBackground != m_darkBackground
        || lighterBackground != m_lighterBackground || selection != m_selection
        || foreground != m_foreground || brightForeground != m_brightForeground
        || muted != m_muted || danger != m_danger || blue != m_blue || green != m_green
        || yellow != m_yellow || orange != m_orange || magenta != m_magenta || cyan != m_cyan;
    m_accent = accent;
    m_background = background;
    m_darkerBackground = darkerBackground;
    m_darkBackground = darkBackground;
    m_lighterBackground = lighterBackground;
    m_selection = selection;
    m_foreground = foreground;
    m_brightForeground = brightForeground;
    m_muted = muted;
    m_danger = danger;
    m_blue = blue;
    m_green = green;
    m_yellow = yellow;
    m_orange = orange;
    m_magenta = magenta;
    m_cyan = cyan;
    if (changed)
        emit this->changed();
}

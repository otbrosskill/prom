#!/bin/sh
set -eu

# Install prom from its GitHub Releases pacman repository.
#
#   curl -fsSL https://github.com/otbrosskill/prom/releases/latest/download/prom-repo-install.sh | sudo sh
#
# The script adds [prom] to /etc/pacman.conf once, keeps a backup, refreshes
# the package databases and installs prom. --remove deletes the repository
# block but leaves the prom package installed.

CONF="${PROM_PACMAN_CONF:-/etc/pacman.conf}"
BACKUP="$CONF.bak.prom"
BEGIN='# >>> prom repository'
END='# <<< prom repository'
REMOVE=0

usage() {
    echo "Install: curl -fsSL <prom-repo-install.sh> | sudo sh"
    echo "Remove:  curl -fsSL <prom-repo-install.sh> | sudo sh -s -- --remove"
}

for argument in "$@"; do
    case "$argument" in
        --remove) REMOVE=1 ;;
        --help|-h) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

if [ "$(id -u)" -ne 0 ]; then
    echo "Запустите через sudo: sudo sh $0" >&2
    exit 1
fi

if [ "$REMOVE" = 1 ]; then
    if grep -qF "$BEGIN" "$CONF"; then
        cp -a "$CONF" "$CONF.bak.prom.$(date +%Y%m%d-%H%M%S)"
        sed -i '/^# >>> prom repository$/,/^# <<< prom repository$/d' "$CONF"
        echo "Репозиторий [prom] удалён из $CONF."
    else
        echo "Репозиторий [prom] не найден в $CONF."
    fi
    echo "Пакет prom оставлен установленным."
    exit 0
fi

if grep -q '^\[prom\]' "$CONF"; then
    echo "Репозиторий [prom] уже настроен."
else
    [ -f "$BACKUP" ] || cp -a "$CONF" "$BACKUP"
    printf '\n%s\n[prom]\nSigLevel = Optional TrustAll\nServer = https://github.com/otbrosskill/prom/releases/latest/download\n%s\n' \
        "$BEGIN" "$END" >> "$CONF"
    echo "Репозиторий [prom] добавлен в $CONF."
    echo "Резервная копия: $BACKUP"
fi

echo "Обновление баз и установка prom..."
pacman -Syu --noconfirm --needed prom

echo
echo "prom установлен. Включить интеграцию с рабочим столом:"
echo "  prom-register --default"

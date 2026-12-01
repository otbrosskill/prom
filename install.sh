#!/bin/sh
set -eu

# Build and install prom from this checkout.
#
# On Arch and Omarchy the package is built with makepkg, so pacman knows about
# it and `pacman -R prom` removes it cleanly. On other distributions the same
# files are copied into /usr/local. The last step registers prom as the file
# manager and wires it into Omarchy when Omarchy is present.

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REGISTER=1
DEPS=1
TEST=1
MAKEPKG_ARGS=""

usage() {
    echo "Usage: $0 [--no-register] [--no-deps] [--no-test] [--noconfirm]"
    echo
    echo "  --no-register  install the files but do not change the default file manager"
    echo "  --no-deps      do not install missing build dependencies"
    echo "  --no-test      skip the test suite"
    echo "  --noconfirm    pass --noconfirm to makepkg"
}

for argument in "$@"; do
    case "$argument" in
        --no-register) REGISTER=0 ;;
        --no-deps) DEPS=0 ;;
        --no-test) TEST=0 ;;
        --noconfirm) MAKEPKG_ARGS="$MAKEPKG_ARGS --noconfirm" ;;
        --help|-h) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

if [ "$(id -u)" -eq 0 ]; then
    echo "Run this as your desktop user, not root. It asks for sudo when needed." >&2
    exit 1
fi

if [ "$DEPS" = 1 ]; then
    if command -v pacman >/dev/null 2>&1; then
        packages="qt6-base qt6-declarative qt6-wayland gcc make fakeroot xdg-utils glib2 udisks2 util-linux desktop-file-utils libarchive"
        missing=$(pacman -T $packages 2>/dev/null || true)
        if [ -n "$missing" ]; then
            echo "Installing missing packages: $missing"
            if command -v omarchy-pkg-add >/dev/null 2>&1; then
                # shellcheck disable=SC2086
                omarchy-pkg-add $missing
            else
                # shellcheck disable=SC2086
                sudo pacman -S --needed --noconfirm $missing
            fi
        fi
    else
        echo "Not an Arch-based system. Install Qt 6, gcc, make, xdg-utils,"
        echo "glib2, udisks2, util-linux and libarchive, then run this again."
    fi
fi

"$ROOT/bin/build"
if [ "$TEST" = 1 ]; then
    "$ROOT/bin/test"
fi

if command -v makepkg >/dev/null 2>&1 && command -v pacman >/dev/null 2>&1; then
    # shellcheck disable=SC2086
    (cd "$ROOT/pkgbuild" && makepkg -fsi $MAKEPKG_ARGS)
else
    PREFIX="${PREFIX:-/usr/local}"
    echo "Installing into $PREFIX"
    sudo install -Dm755 "$ROOT/build/prom" "$PREFIX/bin/prom"
    sudo install -Dm755 "$ROOT/bin/register" "$PREFIX/bin/prom-register"
    sudo install -Dm755 "$ROOT/pkgbuild/omarchy-launch-prom" "$PREFIX/bin/omarchy-launch-prom"
    sudo install -Dm755 "$ROOT/pkgbuild/omarchy-launch-prom-cwd" "$PREFIX/bin/omarchy-launch-prom-cwd"
    sudo install -Dm644 "$ROOT/pkgbuild/prom.desktop" "$PREFIX/share/applications/prom.desktop"
    sudo install -Dm644 "$ROOT/pkgbuild/prom.svg" "$PREFIX/share/icons/hicolor/scalable/apps/prom.svg"
    for size in 16 24 32 48 64 128 256 512; do
        sudo install -Dm644 "$ROOT/src/icons/prom-$size.png" \
            "$PREFIX/share/icons/hicolor/${size}x${size}/apps/prom.png"
    done
    sudo install -Dm644 "$ROOT/pkgbuild/prom.1" "$PREFIX/share/man/man1/prom.1"
    sudo install -Dm644 "$ROOT/LICENSE" "$PREFIX/share/licenses/prom/LICENSE"
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$PREFIX/share/applications" 2>/dev/null || true
    fi
    if command -v gtk-update-icon-cache >/dev/null 2>&1; then
        gtk-update-icon-cache -q -t -f "$PREFIX/share/icons/hicolor" 2>/dev/null || true
    fi
fi

if [ "$REGISTER" = 1 ]; then
    "$ROOT/bin/register" --default
fi

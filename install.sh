#!/bin/bash
# Install or update Scrawl.
#
#   curl -fsSL https://raw.githubusercontent.com/ValenCassa/scrawl/main/install.sh | bash
#
# Options (pass them with `bash -s -- <option>`):
#   --source      build from source instead of downloading the latest release
#   --uninstall   remove Scrawl and its settings
#
# Installs to ~/Applications. Set SCRAWL_INSTALL_DIR to use another folder.
set -euo pipefail

REPO="ValenCassa/scrawl"
BUNDLE_ID="dev.valentin.scrawl"
INSTALL_DIR="${SCRAWL_INSTALL_DIR:-$HOME/Applications}"
APP="$INSTALL_DIR/Scrawl.app"

if [ -t 1 ]; then
    bold() { printf '\033[1m%s\033[0m\n' "$1"; }
    fail() { printf '\033[31merror:\033[0m %s\n' "$1" >&2; exit 1; }
else
    bold() { printf '%s\n' "$1"; }
    fail() { printf 'error: %s\n' "$1" >&2; exit 1; }
fi

mode=install
for arg in "$@"; do
    case "$arg" in
        --source) mode=source ;;
        --uninstall) mode=uninstall ;;
        *) fail "unknown option: $arg" ;;
    esac
done

[ "$(uname -s)" = Darwin ] || fail "Scrawl is a macOS app."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "Scrawl needs macOS 14 or newer."

quit_running() {
    if pgrep -x Scrawl >/dev/null; then
        pkill -x Scrawl || true
        sleep 0.5
    fi
}

if [ "$mode" = uninstall ]; then
    quit_running
    rm -rf "$APP"
    defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
    bold "Scrawl removed."
    exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Prebuilt releases are Apple Silicon only.
download_release() {
    [ "$(uname -m)" = arm64 ] || return 1
    curl -fsSL -o "$tmp/Scrawl.zip" "https://github.com/$REPO/releases/latest/download/Scrawl.zip" || return 1
    ditto -x -k "$tmp/Scrawl.zip" "$tmp/out" && [ -d "$tmp/out/Scrawl.app" ]
}

build_from_source() {
    if ! xcode-select -p >/dev/null 2>&1; then
        xcode-select --install >/dev/null 2>&1 || true
        fail "Building needs the Xcode Command Line Tools. Finish installing them, then run this again."
    fi
    bold "Building from source (takes about a minute)…"
    curl -fsSL "https://github.com/$REPO/archive/refs/heads/main.tar.gz" | tar -xz -C "$tmp"
    (cd "$tmp/scrawl-main" && ./scripts/bundle.sh >/dev/null)
    mkdir -p "$tmp/out"
    cp -R "$tmp/scrawl-main/build/Scrawl.app" "$tmp/out/"
}

downloaded=0
if [ "$mode" != source ]; then
    bold "Downloading the latest release…"
    if download_release; then
        downloaded=1
    else
        echo "No prebuilt release for this Mac, building from source instead."
    fi
fi
[ "$downloaded" = 1 ] || build_from_source

quit_running
mkdir -p "$INSTALL_DIR"
rm -rf "$APP"
ditto "$tmp/out/Scrawl.app" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
open "$APP"

bold "Scrawl is installed in $APP"
echo "Press ⌥⇧D (or your own shortcut) to draw on screen. Settings are in the menu bar icon."

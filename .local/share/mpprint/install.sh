#!/bin/sh
# Installs mpprint for the invoking user, then the CUPS part via sudo. Re-runnable.
# Prerequisites: go, cups, libsecret (secret-tool), systemd, the omarchy shell plugin
# ~/.config/omarchy/plugins/wils.mpprint-prompt, and a prior `mpprint register <link>`.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
[ "$(id -u)" -ne 0 ] || { echo "run as your normal user (it calls sudo itself)" >&2; exit 1; }
command -v secret-tool >/dev/null || { echo "secret-tool missing (install libsecret)" >&2; exit 1; }
[ -f "$HOME/.config/omarchy/plugins/wils.mpprint-prompt/manifest.json" ] || { echo "missing shell plugin wils.mpprint-prompt" >&2; exit 1; }

mkdir -p "$HOME/.local/bin"
( cd "$here" && go build -o "$HOME/.local/bin/mpprint" . )

omarchy plugin enable wils.mpprint-prompt >/dev/null 2>&1 || true
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
xdg-mime default mpprint-handler.desktop x-scheme-handler/mobilityprint

[ -f "$HOME/.config/mpprint/config.json" ] || { echo "no share link yet: open the Install link from the website (or run: mpprint register '<link>'), then re-run" >&2; exit 1; }
sudo "$here/install-system.sh" "$HOME/.local/bin/mpprint" "$HOME/.config/mpprint/config.json"

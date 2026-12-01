#!/bin/sh
# Root part of install.sh. Usage: sudo install-system.sh <mpprint-binary> <user-config.json>
# Installs the binary, the CUPS backend (root-only, so it may enter the user's session),
# the PPD, and one queue per server printer.
set -eu
[ "$(id -u)" -eq 0 ] || { echo "must run as root" >&2; exit 1; }
bin="$1"; cfg="$2"
install -Dm755 "$bin" /usr/local/bin/mpprint
install -Dm700 "$bin" /usr/lib/cups/backend/mobilityprint   # 0700 root: cupsd runs it as root; name selects backend mode
/usr/local/bin/mpprint ppd > /usr/share/cups/model/mobilityprint.ppd
chmod 644 /usr/share/cups/model/mobilityprint.ppd
rm -rf /etc/mpprint   # earlier design kept a config copy here; the keyring replaces it
MPPRINT_CONFIG="$cfg" /usr/local/bin/mpprint queues

# PaperCut Mobility Print (cloud) on Linux without the proprietary client

`mpprint` is an on-demand Go client (pion/webrtc) plus a CUPS backend and an Omarchy shell sign-in prompt. No daemon runs while idle. Every CUPS job to a `MP_<printer>` queue pops a themed sign-in card (username, password, "Save to keyring", **Cancel job**) when no working login is saved.

Tracked in dotfiles: source `~/.local/share/mpprint/` (Go, scripts, README), plugin `~/.config/omarchy/plugins/wils.mpprint-prompt/`, URL handler `~/.local/bin/mpprint-handler` + `~/.local/share/applications/mpprint-handler.desktop`. Never tracked: binaries, `~/.config/mpprint/config.json` (share token), the keyring item.

## Install on a fresh machine
Prerequisites: `go`, `cups`, `libsecret` (`secret-tool`), systemd, Omarchy shell, `sudo` (fingerprint is fine, run in a PTY).
1. Restore the dotfiles (source, plugin, handler, desktop file).
2. Open the school's Install link (`mobilityprint://mp.cloud.papercut.com?token=...`) so the handler saves the share token, or run `mpprint register '<link>'` after step 3's build. The token has no `exp`.
3. `~/.local/share/mpprint/install.sh` (as your user). It builds `~/.local/bin/mpprint`, enables the plugin (`omarchy plugin enable wils.mpprint-prompt`), registers the URL scheme, then `sudo install-system.sh` installs `/usr/local/bin/mpprint`, the root-only (0700) backend `/usr/lib/cups/backend/mobilityprint`, the PPD `/usr/share/cups/model/mobilityprint.ppd`, and one queue per server printer. Re-run after a printer list change.
4. After the first install of the plugin file, `omarchy restart shell` once (see Gotchas). Then `lp -d MP_<name> file.pdf`.

Useful: `mpprint printers`, `mpprint login <user>` (terminal login check, saved to keyring), `mpprint print <printer> file.pdf` (same prompt flow without CUPS), forget the login with `secret-tool clear service mpprint-cloud`.

## How a job flows
CUPS runs the backend as **root** (0700). It maps options (duplex, colour, page size) and runs `systemd-run --user --machine=<uid>@.host --pipe --wait mpprint job ...` with the PDF on stdin, so the work happens inside the job owner's session where the Wayland shell and the keyring exist. `mpprint job` (internal/`job.go`): load login from keyring; none, keyring error, or rejected by server => summon the overlay (`omarchy-shell shell summon wils.mpprint-prompt <json>`), read the answer from a 0600 file in `$XDG_RUNTIME_DIR`, retry until the server accepts or the user cancels (exit 5 = `CUPS_BACKEND_CANCEL`, job shows canceled). A login is saved only after the server accepted it and the box is ticked. A keyring/read failure is shown in the card text.

## Protocol (reverse-engineered from the Chrome extension ndakideadaglgpbblmppfonobpdgggin)
- Signalling: `POST /client/v1/session` (Bearer share token, header `X-PaperCut-Client-Id` = 22 random chars) returns STUN/TURN; `PUT /{id}/offer`, `GET /{id}/answer` (404 = pending), `POST /{id}/candidate`, `GET /{id}/servercandidates?since=`. SDP = base64(JSON `{type,sdp}`).
- Six data channels, created in order: SERVERINFO, CAPABILITIES, TOKEN, PRINTER, JOB, JOBDETAILS. Replies are chunks ending with the text message `FINISH`; errors start `ERROR:`.
- TOKEN: share token -> print token. PRINTER: print token -> printer JSON. JOBDETAILS: `{clientVersion,printToken,printerUrl,params,fileSize}` with `params.credentials={username,password}`; wrong login replies `ERROR:user and password authentication failed`. JOB: raw bytes in 16 KiB chunks. Sending details without the document validates a login without printing.

## Gotchas
- **Backend exit codes:** CUPS_BACKEND_STOP=4 stops the queue, CANCEL=5 cancels the job. Using 4 for "cancel" disabled the queue (`cupsenable` fixes).
- **argv[0]:** cupsd sets the backend's argv[0] to the device URI, so backend mode is detected by `os.Executable()` name `mobilityprint` (else exit 2 = "held for authentication").
- **Backend must be root:** an `lp` backend cannot enter the user session. Hence 0700 root and `systemd-run --machine=UID@.host`; exit status propagates with `--wait`.
- **Shell plugin loading:** the shell caches a plugin directory listing; adding/renaming files after the first load gives `File name case mismatch` / `Non-existent attached object` and `Loader.errorString` ReferenceError (shell.qml:1515). Fix: `omarchy restart shell`. A PanelWindow-derived overlay needs `import Quickshell.Wayland` for `WlrLayershell.namespace`.
- **Test only on Student Sci Printer** (user instruction): every real test prints a page there.
- `sudo` is fingerprint-gated: run installers with a PTY; a timed-out scan falls back to the password prompt.

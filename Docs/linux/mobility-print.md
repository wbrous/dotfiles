# PaperCut Mobility Print (cloud) on Linux without the proprietary client

Source: `~/src/mpprint` (Go + pion/webrtc). On-demand only, no daemon. Installed: `~/.local/bin/mpprint`, `/usr/local/bin/mpprint`, CUPS backend `/usr/lib/cups/backend/mobilityprint` (a copy of the same binary), `/etc/mpprint/config.json` (root:lp 0640), PPD `/usr/share/cups/model/mobilityprint.ppd`, queues `MP_<printer>`, URL handler `~/.local/share/applications/mpprint-handler.desktop`.

## Protocol (reverse-engineered from the Chrome extension ndakideadaglgpbblmppfonobpdgggin)
- Install link `mobilityprint://mp.cloud.papercut.com?token=<JWT sub=tokenCreation>`; the token has no `exp` and still worked after 5 years.
- Signalling: `POST /client/v1/session` (Bearer token, header `X-PaperCut-Client-Id` = 22 random chars) returns STUN/TURN config; `PUT /{id}/offer`, `GET /{id}/answer` (404 = pending), `POST /{id}/candidate`, `GET /{id}/servercandidates?since=`. SDP = base64(JSON `{type,sdp}`).
- Client creates six data channels in order: SERVERINFO, CAPABILITIES, TOKEN, PRINTER, JOB, JOBDETAILS. Replies are chunks ended by the text message `FINISH`; errors start with `ERROR:`.
- TOKEN: send share token, get print token. PRINTER: send print token, get printer JSON. JOBDETAILS: send `{clientVersion,printToken,printerUrl,params,fileSize}`; reply with `remember=true`+credentials is a ~1-year user JWT. JOB: raw document bytes in 16 KiB chunks. Later jobs send `params.rememberedToken` instead of a password.
- Validate credentials/token without printing: send JOBDETAILS and never send the document.

## Gotchas
- cupsd sets backend `argv[0]` to the DEVICE_URI, so `filepath.Base(os.Args[0])` detection fails (exit 2 = "held for authentication"); detect via `os.Executable()` name.
- The backend runs as `lp`: it cannot read `~/.config`; hence `/etc/mpprint/config.json`, re-copied by `install.sh` after re-login.
- `sudo` here is fingerprint-gated: run it with a PTY.

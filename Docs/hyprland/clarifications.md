# Hyprland clarifications

Dated user corrections for Hyprland topics only. Cite when a request contradicts one. Newest last.

## 2026-12-27 Never launch apps with setsid
**Said:** "dont do setsid it just lags forever"
**Wrong:** Started Chromium from an agent shell with `setsid chromium &`.
**Rule:** Launch GUI apps with `hyprctl dispatch 'hl.dsp.exec_cmd("uwsm-app -- <app>")'`, never `setsid` from an agent shell.
**Scope:** agents opening any GUI app, including Chromium for browser work.

# Doubletake (wils.doubletake)

Bar widget for the [doubletake](https://github.com/omarroth/doubletake) AirPlay sender daemon.

- Left click: receivers (hover one for a play-a-video-file button), stream settings (resolution, frame rate, quality, encoder, audio), rescan, mute, stop.
- Right click: stop all mirroring.
- Settings button: a Video & Audio section with live brightness, contrast, saturation, hue and gamma sliders plus a 10-band equalizer with Flat/Bass/Treble/Vocal presets. The look is saved in `~/.config/doubletake/fx.json` and restored whenever the daemon restarts.
- Player button (while a video plays): a floating transport window with play/pause, skip ±10 s, a scrub bar with elapsed/total time, and tabs for the stream settings and the Video & Audio section. Close it with the X; it reopens for the next playback.

## Setup

Install `doubletake-bin` (AUR) and `gst-plugin-va`. Stream settings are saved by the widget to
`~/.config/doubletake/plugin.env` (`DT_ARGS="..."`), so the user service must read it. Create
`~/.config/systemd/user/doubletake.service.d/plugin.conf`:

```ini
[Service]
EnvironmentFile=-%h/.config/doubletake/plugin.env
ExecStart=
ExecStart=/usr/bin/doubletake -daemonize $DT_ARGS
```

then `systemctl --user daemon-reload && systemctl --user enable --now doubletake.service`.
Changing a setting in the widget rewrites the env file and restarts the daemon.

Known: the VA-API encoder shows green edge bars on a 720p Apple TV 3; the Vulkan encoder (`-hwaccel auto` may pick it) crashed the daemon. Software (x264) is the default.

## Audio

- *Doubletake output*: the daemon creates a `doubletake` output while mirroring; route apps to it yourself.
- *System default output*: copies whatever plays on the default output.
- *Mirror: <output>*: pick any PulseAudio/PipeWire monitor (for example a Pulsemeeter virtual output). The widget loads a `module-loopback` from that monitor into the doubletake output while mirroring and unloads it when mirroring stops. The choice is stored as `DT_AUDIO_SOURCE` in `plugin.env`.

## PIN or password

If a receiver asks for a PIN or password, the popup opens by itself with a field for it (a password is masked) and sends it with `doubletake ctl pin`.

## Play a video

Hover a receiver in the popup and click the file button on its right: pick a video in the desktop file chooser
(`omarchy-file-select`) and it plays on that receiver with `doubletake ctl play`. Mirroring already running on that
receiver is stopped first; *Stop all* ends playback. Only absolute paths and http(s) URLs are ever passed on, so a value
can never be read as a `doubletake` flag.

Tests: `bun tests/settings.test.mjs && bun tests/playback.test.mjs && bun tests/fx.test.mjs`.

# doubletake: patched local build

## Stream ends with "broadcast sink backlog limit exceeded"
**Symptom**: Wi-Fi stall (2.4 GHz, many tx retries) -> lag -> daemon ends the stream. `-target-latency-ms` does not help.
**Cause**: `broadcastSinkFrameQueueDuration = 250 * time.Millisecond` in `internal/airplay/capture_broadcast.go` is a constant independent of the latency flag.
**Fix**: build with it set to `5 * time.Second` (v0.7.0 now: also `sharedQueueBudgetCap` in `latency.go` raised 2 s -> 5 s, else `sharedQueueBudget` clamps it back; patch in `~/.local/doubletake-queue.patch`, applies on v0.7.0 tag, clone with `git clone --branch v0.7.0 https://github.com/omarroth/doubletake`):
`CGO_ENABLED=1 go build -trimpath -tags 'gstreamer_cgo fdk_aac' -ldflags='-s -w' -o ~/.local/bin/doubletake ./cmd/doubletake`
and point `~/.config/systemd/user/doubletake.service.d/plugin.conf` `ExecStart=` at `%h/.local/bin/doubletake`. A pacman/AUR update of doubletake-bin does NOT replace this binary; rebuild after upgrading.

## Audio goes silent while video keeps playing
**Symptom**: after a Wi-Fi stall the picture continues but sound is gone for good; log has `audio streaming error: audio read frame: shared audio receiver backlog exceeded`.
**Cause**: `newSharedAudioSink` limit was `audioCaptureStallBuffer` (250 ms); on overflow the audio goroutine exits and is never restarted.
**Fix**: separate `sharedAudioSinkBacklog = 5s` in `internal/airplay/audio_shared.go`. Both limits are vars; `backlog_limits_test.go` pins them to 250 ms for the existing tests. Full diff: `~/.local/doubletake-queue.patch` (v0.7.0; the old v0.6.0 patch no longer applies).

## Omarchy widget says daemon offline (`doubletake-ctl` not found)
**Cause**: v0.7 ships no `doubletake-ctl`; the client is `doubletake ctl`. v0.6.0 patched binaries have no `ctl`, so keep the patched build on v0.7.0+.
**Fix**: widget (`~/.config/omarchy/plugins/wils.doubletake/BarWidget.qml`) calls `doubletake ctl ...`.

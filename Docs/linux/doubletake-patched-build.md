# doubletake: patched local build

## Stream ends with "broadcast sink backlog limit exceeded"
**Symptom**: Wi-Fi stall (2.4 GHz, many tx retries) -> lag -> daemon ends the stream. `-target-latency-ms` does not help.
**Cause**: `broadcastSinkFrameQueueDuration = 250 * time.Millisecond` in `internal/airplay/capture_broadcast.go` is a constant independent of the latency flag.
**Fix**: build v0.6.0 with it set to `5 * time.Second`:
`CGO_ENABLED=1 go build -trimpath -tags 'gstreamer_cgo fdk_aac' -ldflags='-s -w' -o ~/.local/bin/doubletake ./cmd/doubletake`
and point `~/.config/systemd/user/doubletake.service.d/plugin.conf` `ExecStart=` at `%h/.local/bin/doubletake`. A pacman/AUR update of doubletake-bin does NOT replace this binary; rebuild after upgrading.

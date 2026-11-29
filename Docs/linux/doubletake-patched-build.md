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

## Samsung TV (FamilyRoom, LS03B) resets mirroring: "PTP timing unavailable ... omitted timingPeerInfo.ClockID"
**Symptom**: PIN pairing works, TV shows its AirPlay landing screen then drops; log has `[EVENT] channel failed: ... connection reset by peer`, then the NTP retry also fails. After repeated failures the TV stops answering port 7000 until power-cycled.
**Cause**: the TV is itself the PTP grandmaster (ClockID = its MAC as EUI-64, `68:fc:ca:ff:fe:a4:ea:8b`) but never puts `ClockID` in the SETUP reply, and expects the sender to answer on UDP 319/320 and send `SETPEERS`. Stock doubletake binds nothing there.
**Fix** (patch in `~/.local/doubletake-queue.patch`, applies on top of v0.7.0 `3c76832`; source in `~/Projects/doubletake/src`): new `passive` PTP follower (`receiverMasterPTP` in `ptp_clock.go`, `followObservedMaster` in `mirror.go`) sends `SETPEERS`, reads the TV's Announce/Sync/Follow_Up, and maps media time onto the TV's clock. Opt in per device in `~/.config/doubletake/plugin.env`: `DOUBLETAKE_PTP_FOLLOW_DEVICES="68:FC:CA:A4:EA:8B"` (comma-separated device IDs). Other receivers keep stock behavior.
**Preconditions**:
- the process must bind UDP 319/320: `sudo sysctl net.ipv4.ip_unprivileged_port_start=319`, persist with `echo net.ipv4.ip_unprivileged_port_start=319 | sudo tee /etc/sysctl.d/99-ptp.conf` (`setcap` on the binary is ignored under `/tmp` because it is `nosuid`, and is wiped on every rebuild).
- ufw defaults to inbound DROP: `sudo ufw allow from 192.168.1.250` so the TV's PTP/media packets reach us.
**Test without the screen**: `DOUBLETAKE_PTP_FOLLOW_DEVICES=68:FC:CA:A4:EA:8B doubletake -debug -test -no-audio -target 192.168.1.250 -device-id 68:FC:CA:A4:EA:8B` (stop the user service first); a moving ball on the TV means it works.

## Live picture/EQ and pause/seek for file playback (local patch)
Added to the local build (patch `~/.local/doubletake-queue.patch`, source `~/Projects/doubletake/src`):
- `doubletake ctl video-adjust brightness=.. contrast=.. saturation=.. hue=.. gamma=..` (any subset; ranges -1..1, 0..2, 0..2, -1..1, 0.01..10) and `doubletake ctl eq G0..G9|reset` (dB, -24..12) change every running and future stream live. Implemented with named `videobalance`/`gamma` elements after `videorate` (8-bit NV12/I420 system-memory encoders only; VA-memory/Vulkan/10-bit paths are left untouched) and `equalizer-10bands` in the PCM chain; state lives in `internal/airplay/effects.go`.
- `doubletake ctl pause|resume [ip]`, `seek MS [ip]`; `status` streams gain `position_ms`, `duration_ms`, `paused`, and top-level `video_adjust` / `eq_bands`. File playback is paced by `mediaPlaybackTimeline` (`media_transport.go`): pause/resume shift the running-time->local mapping, a seek rebases it *before* the flushing seek so new frames are not seen as late, and samples scheduled >10 s ahead (left over from before a seek) are dropped.
- The bar widget plugin `wils.doubletake` drives all of it (Settings button in the popup, floating player window).

## Samsung mute/unmute and seeking (local patch)
- Samsung answers `SET_PARAMETER volume` with HTTP 500 but applies it; the patch verifies with `GET_PARAMETER` and treats a matching level as success. Mute now reads the TV's live level first, so unmute restores it (the TV reports its volume, e.g. -18.9 dB).
- Scrubbing a file dropped RTP packets in the flushing seek and ended the stream (`RTP video: sequence discontinuity`); the media-playback reader now skips the damaged frame (`resyncOnLoss`).
- `DOUBLETAKE_PTP_FOLLOW_DEVICES` now lives in `~/.config/systemd/user/doubletake.service.d/ptp-follow.conf`, NOT `plugin.env`: the bar widget rewrites `plugin.env` on any setting change and silently dropped it (symptom: `PTP timing unavailable` again).

## Seek froze/blacked the picture, and no audio after a new session (Samsung)
- **Seek**: sample stamps after a flushing seek are media positions (stream time, e.g. ~200 s), not running time from 0, so every post-seek picture/sample was dropped as "too far ahead". `mediaPlaybackTimeline.localPTS` now subtracts the seek position, stragglers before it are dropped, and video is held until the first IDR after a seek (`[SEEK]` lines with `-debug`).
- **No audio at session start**: the TV resets its AirPlay volume to -144 dB when a session ends; the stock heuristics then treat that as "overly quiet" and start the next session at -27 dB (inaudible; min is -30). Not fixed in code yet; workaround: `doubletake ctl volume 192.168.1.250 -20` (or the TV remote) after connecting.

## Silent audio after a seek (Samsung)
**Symptom**: after scrubbing a file the picture resumes but there is no sound at any volume.
**Cause**: the seek restarts the pipeline's own RTP counter; `audioRTPClock.mapFramePosition` re-anchored RTP right after the last sent frame and sent a "reset" TimeAnnounce, so RTP went *backwards* (mod 2^32 a ~97391 s jump) against a network clock that kept moving, and the TV discarded the audio as old.
**Fix**: a forward gap (> 100 ms) in frame PTS now stays in the RTP timeline as silence and sends no reset (`audio_frame.go`). Check with `-debug`: successive `[AUDIO-SYNC]` lines must have dRTP/44100 == dNet/2^32 (network is Q32.32 seconds) across seeks, and no `reset source clock mapping` lines.

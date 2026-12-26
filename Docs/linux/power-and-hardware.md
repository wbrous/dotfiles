# Power, Thermals and Hardware on Linux

Hot/loud/hungry idle laptops: check the power profile before blaming processes.

## CPU hot / high power while idle

**Symptom:** Linux laptop (AMD/Framework/Omarchy) runs hot with loud fan and high power draw while apparently idle.

**Cause:** Often the power profile, not a runaway process: `performance` sets governor and EPP to `performance`, keeps boost on, and sets the ACPI platform profile to performance — idle cores sit near max clock (~4.7 GHz).

**Fix — read-only diagnosis first (run in parallel):**
```sh
powerprofilesctl get; powerprofilesctl list
cat /sys/devices/system/cpu/cpu0/cpufreq/{scaling_governor,energy_performance_preference}
cat /sys/firmware/acpi/platform_profile
cat /sys/devices/system/cpu/amd_pstate/status
grep MHz /proc/cpuinfo | sort -t: -k2 -nr | head
sensors   # k10temp Tctl, fan RPM — quantifies heat
ps -eo pid,ppid,pcpu,etimes,args --sort=-pcpu | head   # prefer over top -b (truncated/0% in sandbox)
```
Short-lived busy processes (e.g. many 100%-for-<1s `gh` invocations) indicate something polling — find the parent by sampling `ps` repeatedly; a single shot misses them.

**Fix to propose (do not run without user consent):** `powerprofilesctl set balanced` (or `power-saver`), then re-check `sensors`. If it reverts, find what sets the profile (keybind, Omarchy toggle, firmware).

**Pitfalls:** Do NOT `grep -r` over `~/.config/omarchy` — theme `.git` pack files dump binary garbage; restrict to `*.lua`, `*.conf`, `bin/`. A process (e.g. omp itself) at ~60% CPU also contributes, but performance mode amplifies it.

_Migrated from: linux-idle-cpu-hot-high-power-diagnosis_

## Bluetooth icon missing from the Omarchy bar (MT7925, Framework)

**Symptom:** `omarchy.bluetooth` is in the bar layout but invisible; `bluetoothctl show` says `No default controller available`; kernel log: `hci0: Execution of wmt command timed out`, `Failed to send wmt func ctrl (-110)`, then `usb 3-5: device descriptor read/64, error -110`.
**Cause:** the widget hides itself when there is no adapter (`/usr/share/omarchy/shell/plugins/panels/bluetooth/Panel.qml`, `visible: panelAvailable`). The adapter's USB device is wedged. First seen 2026-12-26 on the first boot after `linux-firmware-mediatek` 20261124 -> 20261224 (BT firmware build 20261126) and linux-omarchy 7.3.10; firmware as cause is unconfirmed.
**Fix:** reloading `btusb`/`btmtk` did not help. Try a full power off (not reboot). If it recurs, roll back: `sudo pacman -U /var/cache/pacman/pkg/linux-firmware-mediatek-20261124-1-any.pkg.tar.zst`.

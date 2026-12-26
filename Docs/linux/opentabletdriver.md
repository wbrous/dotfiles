# OpenTabletDriver

## Wacom CTL-6100WL over Bluetooth is not detected (OTD 0.6.8.1)

**Symptom:** tablet works over USB (`056a:03c7`), not over Bluetooth (`056a:03c8`).

**Cause:** the BT report parser and enumeration of hidraw devices without a USB parent are unmerged: OpenTabletDriver PR 4672 and HIDSharpCore PR 31.

**Fix:** patched package in `~/.local/src/otd-bt/pkg` (local git repo): `makepkg -f && sudo pacman -U opentabletdriver-0.6.8.1-1.1-*.pkg.tar.zst`, then `systemctl --user restart opentabletdriver`. A newer repo `opentabletdriver` overwrites it on system update; check PR 4672 is in that release, else rebase the patches. The center (power) button is deliberately unbound over BT.

## MT7925 Bluetooth gone: "No default controller available"

**Symptom:** `usb 3-5: device descriptor read/64, error -110` / `unable to enumerate USB device` (Framework, MT7925); adapter absent from `lsusb`.

**Cause:** radio firmware wedged. Reloading `btusb` does not recover it. Do NOT unbind/rebind the xHCI controller: the radio then retries enumeration in a loop, stalls udev and drops other devices on the bus. Stop the loop with `echo 1 | sudo tee /sys/bus/usb/devices/3-0:1.0/usb3-port5/disable` (until power-off).

**Fix:** full power off (not reboot), then power on; verified 2026-12-26.

## Pair CTL-6100WL over Bluetooth

Unplug USB, hold the center button until the LED blinks, pair `Wacom Intuos PBM` (`bluetoothctl`: `scan on`, `pair`, `trust`, `connect`). OTD then uses `IntuosV2BluetoothReportParser`.

## No pen pressure in apps (any connection)

**Cause:** `Absolute Mode` creates a virtual mouse-like device without `ABS_PRESSURE`.

**Fix:** `otd setoutputmode "Wacom CTL-6100WL" OpenTabletDriver.Desktop.Output.LinuxArtistMode && otd save-defaults` (creates `OpenTabletDriver Virtual Artist Tablet`).

# facetimehd-toggle

> `tnorman42` (Tim Norman) is a 50-something-year-old curmudgeon of a software engineer (founder, ex-Google, blah blah blah) who is enjoying pushing his AI agents to their limits. This repo is co-developed with Google Antigravity (Gemini) and reviewed by Tim.

On-demand privacy and battery toggle for the Apple Broadcom FaceTime HD PCIe webcam (`14e4:1570`, `facetimehd`) on Linux — keeping the driver unloaded and the PCIe device power-gated by default from boot, with a one-click GNOME top-bar toggle and CLI when you need video calls.

## Why?

The reverse-engineered `patjak/facetimehd` driver works great for video calls, but leaving it loaded 24/7 keeps the Broadcom PCIe camera hardware powered and increases idle battery draw (and can complicate sleep/hibernate). Keeping `facetimehd` blacklisted at boot and loading it only during calls gives you:

- **Hardware-level privacy:** the FaceTime HD `/dev/video*` device does not exist when the camera is off.
- **Zero idle power draw:** a boot-time udev rule (`99-facetimehd-pm.rules`) plus `facetimehd-ctl off` keep the `14e4:1570` PCIe endpoint (and its parent bridge on unload) in `power/control = auto`.
- **One-click UX:** top-bar GNOME indicator (subtle icon when off, red **Cam ON** pill when active) + `webcam` CLI + app launcher.

## Hardware Applicability

- **Tested on:** Apple `MacBook10,1` (2017 12-inch MacBook), Ubuntu 26.04.1 LTS, Linux `7.0.0`, GNOME Shell 50 (Wayland).
- **Expected to apply to:** Any Intel MacBook with a Broadcom `14e4:1570` PCIe FaceTime HD camera (MacBook Air/Pro/12-inch ~2013–2017) running `patjak/facetimehd`. PCI device, bridge addresses, and FaceTime HD `video4linux` device nodes are discovered dynamically by vendor/device ID (`14e4:1570`) so multi-camera setups (USB webcams, `v4l2loopback`) are handled cleanly. The CLI works on any desktop/WM; the optional GNOME extension targets GNOME Shell 46–50. *Only `MacBook10,1` has been directly tested so far.*

## Prerequisites

Install the FaceTime HD kernel module and Apple firmware first:
- [`patjak/facetimehd`](https://github.com/patjak/facetimehd)
- [`patjak/facetimehd-firmware`](https://github.com/patjak/facetimehd-firmware)

## Install

```bash
git clone https://github.com/tnorman42/facetimehd-toggle.git
cd facetimehd-toggle
sudo ./install.sh
```

On non-GNOME desktops, pass `--no-gnome`:

```bash
sudo ./install.sh --no-gnome
```

To enable the GNOME Shell extension (log out/in once on Wayland if GNOME hasn't discovered the new extension directory yet):

```bash
gnome-extensions enable facetimehd-toggle@tnorman42
```

## Usage

- **GNOME top bar:** Click the camera icon (or activate via keyboard focus + `Space`/`Enter`) to toggle on/off. A red **Cam ON** pill stays visible while `facetimehd` is loaded (synced every 5 s via a zero-subprocess `/sys/module/facetimehd` stat check).
- **CLI:**
  ```bash
  webcam on
  webcam off
  webcam toggle
  webcam status
  ```
- **App Launcher:** Search for **Toggle Webcam** in GNOME Activities.

## Security Model

- `/usr/local/sbin/facetimehd-ctl` is root-owned (`0755`), uses a fixed `PATH`, rejects extra arguments, and accepts only three literal verbs: `on`, `off`, `status`.
- `/etc/sudoers.d/99-facetimehd-toggle` (validated with `visudo -cf` during install) grants passwordless `sudo` **only** to those three exact commands for the installed non-root user — no arbitrary arguments or shell execution.

## Uninstall

```bash
sudo ./uninstall.sh
```

If running from a root shell (where `$SUDO_USER` is unset), pass `--user USERNAME` so your GNOME extension is also disabled and removed. Log out and back in if the GNOME indicator remained visible during uninstall.

## License

Dedicated to the public domain under **CC0 1.0 Universal** ([LICENSE](LICENSE)). No rights reserved; no attribution required.

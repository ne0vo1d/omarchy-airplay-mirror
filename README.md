# Omarchy AirPlay Receiver

An Omarchy shell plugin that turns an Omarchy machine into an AirPlay
mirroring receiver (screen and audio), so another Omarchy machine running
[omarchy-airplay](https://github.com/ETroll/omarchy-airplay) can mirror to it.

It wraps [UxPlay](https://github.com/FDH2/UxPlay) in an on-demand systemd user
service and adds a bar toggle.

## Status: Phase 1 MVP, untested on real Omarchy machines

This plugin has reached Phase 1 MVP status with working helpers, CI, and test scripts. The core functionality is implemented and passes automated tests, but has not been verified on real Omarchy hardware yet.

What works (tested in automated tests and loopback):

- Control helpers: start, stop, toggle, status work through bin/ scripts
- Configuration: settings from manifest.json are wired through to UxPlay command line
- Auto-off timer with configurable timeout (default 60 minutes, 8 hour hard limit)
- Dependency checking with clear install hints (bin/omarchy-airplay-mirror-deps)
- Firewall helper for per-sender IP rules (bin/omarchy-airplay-mirror-firewall)
- Systemd user unit template with security hardening
- Connection notice implementation (untested on real hardware)
- DoubleTake 0.7.0 to UxPlay 1.73.7 loopback test (software H.264, 30 fps)

What needs testing on real Omarchy hardware (see [docs/TESTING.md](docs/TESTING.md)):

- Omarchy shell: does it load the service and bar widget correctly
- UxPlay window on Hyprland: class, title, fullscreen behaviour
- Hardware decode: vah264dec (Intel/AMD) or nvh264dec (NVIDIA)
- Audio end to end: does pipewiresink work, any sync issues
- Latency measurement: wired and WiFi, with hardware and software decode
- Connection notice: does it appear without -d, is it timely
- Firewall rules: do they persist and work with real traffic
- Auto-off timer: does it fire reliably, does it survive sleep/resume
- Sender port pass-through: needs omarchy-airplay issue #17 / PR #18

See [docs/PLAN.md](docs/PLAN.md) for the full plan and [docs/TESTING.md](docs/TESTING.md) for step-by-step test instructions.

## Security: read this first

UxPlay's `-pin` and `-pw` options did **not** stop a DoubleTake sender in
testing, and `-restrict`/`-allow` cannot allowlist DoubleTake because it uses a
new device ID on every unpaired connection. While the receiver is on, anyone on
your network running DoubleTake can put video and sound on your screen.

So this plugin:

- keeps the receiver **off by default** and never starts it at login (the
  unit has no `[Install]` section);
- turns it off again after an **auto-off timer** (60 minutes by default, with
  an 8 hour hard limit in the unit);
- offers a **ufw helper** that opens the receiver ports to one sender address
  only;
- shows a **notification** when a sender connects (untested, see below).

Only turn it on, on networks you trust, when you are about to use it.

## How it works

```
Sender (omarchy-airplay + DoubleTake)        Receiver (this plugin)
  discovers _airplay._tcp via Avahi   <--    UxPlay registers via avahi-daemon
  doubletake -target IP -port 7101    -->    systemd --user: uxplay -p 7100 ...
                                             video: H.264 decode -> waylandsink
                                             audio: pipewiresink
```

UxPlay runs with fixed ports: TCP and UDP 7100 to 7102 by default. The AirPlay
control port is base + 1 (7101), which is what the sender has to connect to.

**Sender side change needed:** omarchy-airplay currently does not pass the
discovered port to DoubleTake, so it tries port 7000. That is
[issue #17](https://github.com/ETroll/omarchy-airplay/issues/17) /
[PR #18](https://github.com/ETroll/omarchy-airplay/pull/18) upstream. Until that
lands, mirroring to this receiver needs a patched sender or a manual
`doubletake -target <ip> -port 7101`.

## Requirements

On the receiving machine:

- Omarchy with a plugin-capable `omarchy-shell`.
- [UxPlay](https://aur.archlinux.org/packages/uxplay) from the AUR.
- Avahi with `avahi-daemon` running.
- GStreamer: `gst-plugins-bad` (waylandsink), `gst-plugin-pipewire`
  (pipewiresink), `gst-libav` (software decode fallback).
- Optional hardware decode: `gst-plugin-va` (vah264dec, Intel and AMD) or
  nvh264dec (NVIDIA).
- Optional firewall helper: `ufw` and Polkit's `pkexec`.

```sh
sudo pacman -S --needed avahi gstreamer gst-plugins-base gst-plugins-good \
  gst-plugins-bad gst-plugin-pipewire gst-plugin-va gst-libav
yay -S --needed uxplay
sudo systemctl enable --now avahi-daemon
```

Then check everything is there:

```sh
bin/omarchy-airplay-mirror-deps
```

## Install (development checkout)

The repository is not published yet. For local testing, link a checkout into
your plugin folder (the same way omarchy-airplay documents it):

```sh
git clone <this repo> ~/Work/omarchy-airplay-mirror
cd ~/Work/omarchy-airplay-mirror
ln -s "$PWD" ~/.config/omarchy/plugins/io.github.ne0vo1d.omarchy-airplay-mirror
omarchy plugin validate "$PWD"
omarchy-shell shell rescanPlugins
omarchy plugin enable io.github.ne0vo1d.omarchy-airplay-mirror
```

The systemd unit is written with the real path of the checkout, so move or
delete the checkout only after running `bin/omarchy-airplay-mirror-ctl remove-unit`.
Once published, `omarchy plugin add <repo url> --enable` will be the normal
route.

Optional: add the window rules from [hypr/omarchy-airplay-mirror.lua](hypr/omarchy-airplay-mirror.lua)
to your Hyprland config. The window match in that file is a placeholder until
it is checked on a real machine.

## Use

Click the bar icon to turn the receiver on or off. Settings (receiver name,
base port, auto-off minutes, video sink, decoder, audio sink) are in the
widget settings.

From a terminal or a keybinding:

```sh
omarchy-shell io.github.ne0vo1d.omarchy-airplay-mirror toggle
omarchy-shell io.github.ne0vo1d.omarchy-airplay-mirror status
```

Or without the shell:

```sh
bin/omarchy-airplay-mirror-ctl start --auto-off 30
bin/omarchy-airplay-mirror-ctl status
bin/omarchy-airplay-mirror-ctl stop
journalctl --user -u omarchy-airplay-mirror -f
```

### Firewall

If ufw is on, allow one sender at a time:

```sh
bin/omarchy-airplay-mirror-firewall allow 192.168.1.20      # sender's IPv4
bin/omarchy-airplay-mirror-firewall revoke 192.168.1.20
DRY_RUN=1 bin/omarchy-airplay-mirror-firewall allow 192.168.1.20   # print only
```

This opens TCP and UDP 7100 to 7102 and UDP 5353 (mDNS) from that address
only. Polkit asks for your password for each change.

## Layout

| Path | What it is |
| --- | --- |
| `manifest.json` | Plugin manifest, kinds `service` and `bar-widget` |
| `Service.qml` | Headless service: state, start/stop, IPC |
| `BarWidget.qml` | Bar toggle |
| `bin/omarchy-airplay-mirror-ctl` | start, stop, status, unit install |
| `bin/omarchy-airplay-mirror-run` | Unit ExecStart: runs UxPlay, connection notice |
| `bin/omarchy-airplay-mirror-deps` | Dependency check, installs nothing |
| `bin/omarchy-airplay-mirror-firewall` | Per-sender ufw rules |
| `systemd/omarchy-airplay-mirror.service.in` | User unit template |
| `hypr/omarchy-airplay-mirror.lua` | Hyprland window rule snippet |
| `docs/PLAN.md` | Plan and test list |

State lives in `~/.config/omarchy-airplay-mirror/receiver.conf` and the unit
is written to `~/.config/systemd/user/omarchy-airplay-mirror.service`.

## Remove

```sh
bin/omarchy-airplay-mirror-ctl remove-unit
omarchy plugin remove io.github.ne0vo1d.omarchy-airplay-mirror
```

Revoke any firewall rules you added first. Remove UxPlay with your AUR helper
if you no longer need it.

## Credits

- [UxPlay](https://github.com/FDH2/UxPlay) by FDH2 and contributors does all
  the AirPlay receiving. This plugin only starts and stops it.
- [DoubleTake](https://github.com/omarroth/doubletake) by omarroth is the
  Linux AirPlay sender on the other end.
- [omarchy-airplay](https://github.com/ETroll/omarchy-airplay) by ETroll is the
  sender plugin, and this plugin follows its layout and conventions.
- [Omarchy](https://omarchy.org) for the shell plugin system.

## Licence

[MIT](LICENSE). UxPlay (GPL-3.0) and DoubleTake (LGPL-3.0) are run as separate
programs and are not bundled, so their licences do not apply to this plugin's files.

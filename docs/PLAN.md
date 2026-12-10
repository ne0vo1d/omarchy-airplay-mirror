# Plan: Omarchy to Omarchy AirPlay receiver

Trimmed from the research plan written 2026-12-10. Research only at that point:
nothing was pushed or posted, and upstream repos were read only.

## Summary

Keep DoubleTake as the sender (it is what omarchy-airplay already uses) and
add UxPlay as the receiver on the second Omarchy machine. Wrap UxPlay in a
small Omarchy shell plugin of kind `service` plus `bar-widget`, run it as a
systemd user unit, and let the sender discover it through `_airplay._tcp` like
any Apple TV.

A loopback test (Debian VM, details below) showed DoubleTake 0.7.0 opening a
mirroring session against UxPlay 1.73.7, with UxPlay decoding about 30 fps.
It used software H.264, no real display and no real audio, so it proves the
handshake and video path only.

## Key findings

1. **No access control against DoubleTake.** With UxPlay `-pin`, DoubleTake
   tries HAP pair-setup, gets an empty response, then falls back to "raw
   binary" pairing, which UxPlay accepts without a PIN. With `-pw`, a sender
   with the right `DOUBLETAKE_CODE` connected; a wrong password was not
   tested cleanly. `-restrict` rejected DoubleTake, but its device ID changes
   on every connection, so `-allow <id>` cannot allowlist it. Mitigations:
   receiver off by default with an auto-off timer, per-sender ufw rules, and
   an on-screen notice when a connection starts. Longer term: an upstream fix
   (stable device ID, HAP PIN pairing that works with UxPlay `-pin`).
2. **Orchard Apple TV is not a usable receiver yet.** Per Orchard's
   compatibility table (2026-12-09), Apple TV HD and Apple TV 4K (1st gen)
   have no working GPU, Wi-Fi, HDMI audio or hardware video decode. iPads
   with working GPU, Wi-Fi and sound are the realistic early Orchard
   receivers (UxPlay's AUR package lists x86_64 and aarch64).
3. **Sender needs the port.** UxPlay does not listen on 7000. The sender has
   to pass the discovered port (`-port`) to DoubleTake. That is issue #17 /
   PR #18 on ETroll/omarchy-airplay.

## Architecture

```
Sender Omarchy machine                                   Receiver Omarchy machine
----------------------                                   ------------------------
omarchy-airplay plugin (existing)                        this plugin (new)
  avahi-browse _airplay._tcp  <---- mDNS (UDP 5353) ---- avahi-daemon  <- UxPlay registers
  spawn: doubletake -target IP -port N+1 -device-id ID   systemd --user: uxplay -p N ...
  portal screencast -> PipeWire -> GStreamer H.264       uxplay -> H.264 decode -> waylandsink
  audio monitor -> ALAC                                  audio -> pipewiresink
        \---- TCP N..N+2 (RTSP, mirror data) + UDP N..N+2 (timing, audio) ---->
```

Receiver details:

- Packages: `uxplay` (AUR), `avahi`, `gst-plugin-pipewire`, `gst-plugins-bad`
  (waylandsink), `gst-plugin-va` (vah264dec), `gst-libav`. NVIDIA
  proprietary: `nvh264dec`.
- Flags: `-n "<hostname> Omarchy" -nh -p 7100 -vs waylandsink -as pipewiresink
  -vsync no`. `-vsync no` is UxPlay's recommendation for pure mirroring. Add
  `-fps 60` only if measured to help. `-s WxH` can advertise the display size.
- Ports observed with `-p 7100`: TCP 7100 (mirror data), TCP 7101
  (AirPlay/RTSP control, the port advertised in `_airplay._tcp` and
  `_raop._tcp`), UDP 7100 to 7102. Plus UDP 5353 for mDNS. UxPlay's README
  says to open three UDP and three TCP ports.
- Discovery: the `_airplay._tcp` record includes `deviceid=`, `model=AppleTV3,2`,
  `features`, `pk`, so the sender's existing `deviceid=` parser works. UxPlay
  registers on every interface (including `docker0` and `lo` in the test VM),
  so the sender should skip loopback and container addresses.

Sender changes (small, separate, need Steve's approval before going anywhere):

- Pass the discovered port as `-port` (issue #17 / PR #18).
- Treat "no stored credential" as normal for UxPlay: DoubleTake paired by raw
  pairing and saved nothing, so the paired icon and Forget button do not apply.

Why a separate plugin: a receiver has a different lifecycle (long-running
local daemon, inbound firewall rules) from the sender (one child process per
session), the upstream repo has many open PRs, and a separate plugin does not
depend on upstream merges. A "Receive" section inside omarchy-airplay can be
offered to ETroll later, once this works.

## Latency knobs

Not measured yet. DoubleTake logged a base latency policy of video 75 ms and
audio 85 ms in the loopback session; the sender plugin default is 180 ms.

- Sender: `-target-latency-ms`, `-fps`, `-bitrate`, `-resolution`, `-hwaccel`,
  `-video-codec` (h264 is the compatible default).
- Receiver: `-vsync no`, hardware decode (`vah264dec`, `nvh264dec`), `-avdec`
  as fallback, `-fps`, sink choice (`waylandsink`, `glimagesink`).
- Network: wired or 5 GHz, Wi-Fi power save off.
- An unverified third-party note claims DoubleTake latency below 80 ms made a
  receiver drop the session. Treat as a hint to test.

Measurement: run a millisecond clock on the sender screen, photograph both
screens together at high shutter speed, repeat 20 times, report median and
worst case, with and without hardware decode, wired and Wi-Fi.

## Alternatives considered

| Path | For | Against |
| --- | --- | --- |
| AirPlay (DoubleTake to UxPlay) | One casting story for Apple TV, AirPlay TVs, Macs and now Omarchy machines. Sender plugin exists. | Reverse engineered on both ends, no allowlist, likely higher latency, no remote input. |
| Sunshine plus Moonlight | Low latency, hardware encode/decode, input, PIN pairing. | Not AirPlay, separate UI and discovery. |
| wayvnc | Simple, remote control. | Not built for smooth video or audio. |
| GStreamer RTP or wf-recorder to mpv | Fully controllable. | Build pairing, discovery, sync and UI yourself. |

For gaming-grade latency between two Omarchy machines, Sunshine plus Moonlight
is probably better. AirPlay is the right choice when the goal is one casting
story that also covers Apple TV and Apple devices.

## What was tested (loopback only)

Debian 13 VM, no GPU, no display, no PipeWire, software H.264.

1. mDNS: UxPlay registered `_airplay._tcp` and `_raop._tcp`.
2. Session: `doubletake -target <ip> -port 7101 -test` completed pair-setup
   (raw, no PIN), pair-verify, FairPlay handshake and SETUP; UxPlay started
   mirroring at 1920x1080. Same on UxPlay 1.71 and 1.73.7.
3. Decode: about 30 fps, droprate 0, over 12 s.
4. Audio negotiation: ALAC chosen, ran 12 s without error. Actual audio flow
   not verified.
5. `-pin` and `-pw`: DoubleTake still connected.
6. `-restrict`: rejected; `-restrict -allow <id>`: also rejected (ID changes).

Not tested: real Hyprland display, waylandsink, hardware decode/encode, real
audio, latency, Wi-Fi, ufw rules, two real machines, anything on Orchard.

## Phases

**Phase 0, spike on real hardware (1 to 2 days).** Two Omarchy machines.
Install `uxplay` and `gst-plugin-va`. Run UxPlay by hand with
`-vs waylandsink -as pipewiresink -p 7100`, mirror with the sender plus the
`-port` change. Record: window class/title and behaviour on Hyprland, hardware
decode, audio end to end, latency, resolution, Wi-Fi behaviour, and whether
"connection request from" appears in the log without `-d`.

**Phase 1, MVP receiver plugin (this repo, nothing pushed upstream).**

- [x] Scaffold: manifest (`service` + `bar-widget`), bar toggle, service with IPC.
- [x] UxPlay config generated from settings, systemd user unit, fixed ports,
      auto-off timer (default 60 minutes), 8 hour hard limit.
- [x] Dependency check that lists missing packages and installs nothing.
- [x] ufw helper for one sender IP and the port range.
- [x] Hyprland window rule snippet (match is a placeholder).
- [x] GitHub Actions CI: shellcheck, plugin validation, systemd unit verification, tests.
- [x] Test suite: 25 automated tests for bin/ helpers, all passing.
- [x] docs/TESTING.md: two-machine test instructions with latency measurement.
- [x] README updated: clear separation of what works vs what needs hardware testing.
- [ ] Verify all of the above on a real Omarchy machine.
- [ ] Sender side `-port` pass-through (small patch, Steve's approval first).

**Phase 2, polish.** Panel with status and active sender, verified connection
notice, sender allowlist UI, show "Omarchy" in the sender list, i18n,
`omarchy plugin validate` in CI.

**Phase 3, audio only (optional).** shairport-sync (AirPlay 2 audio, PipeWire,
NQPTP) and the PipeWire RAOP sink for "Omarchy speakers". Decide whether it
and UxPlay are mutually exclusive, since both advertise `_raop._tcp`.

**Phase 4, Orchard devices.** Only once Orchard shows working Wi-Fi, GPU and
audio for the target board. iPads first.

**Phase 5, upstream.** Offer the receiver to ETroll as part of omarchy-airplay,
and consider DoubleTake/UxPlay fixes (stable device ID, HAP PIN pairing). Only
on Steve's say-so.

## Risks

1. Two independent reverse-engineered implementations: any change on either
   side or an Apple protocol change can break interop. DoubleTake is young
   and has a single maintainer.
2. No access control against DoubleTake clients while the receiver is on.
3. Licences: DoubleTake is LGPL-3.0 and implements FairPlay SAP; UxPlay is
   GPL-3.0. Running them as separate processes does not affect this plugin's
   licence, but anyone bundling them should check.
4. Hyprland window handling, decoder choice and waylandsink behaviour are
   untested.
5. Audio capture and playback not verified; AirPlay sync is hard.
6. Avahi may not be enabled by default. UxPlay 1.73.7 needs Avahi; v1.74
   (experimental) has built-in mDNS.
7. A machine running both plugins may see its own receiver in the sender list,
   or stale entries on `docker0`/loopback.
8. Plugins run unsandboxed. A receiver that opens inbound ports deserves
   careful review.

## Open questions

1. Hardware for the spike: which two machines, which GPUs, wired or Wi-Fi,
   which one is the receiver?
2. Is Apple TV the goal for Tom's setup, or is any Orchard device fine?
3. Is on demand plus firewall plus notice enough, or should we also pursue an
   upstream fix for real PIN pairing?
4. Should iPhones and Macs be allowed to mirror too? It comes free with
   UxPlay but widens the attack surface.
5. Receiver window: fullscreen on a dedicated workspace, or floating?

## Sources

- ETroll/omarchy-airplay: https://github.com/ETroll/omarchy-airplay
- DoubleTake: https://github.com/omarroth/doubletake (v0.7.0)
- UxPlay: https://github.com/FDH2/UxPlay, AUR https://aur.archlinux.org/packages/uxplay
- Omarchy shell plugins: https://omarchy.org/manual/shell-plugins/
- Orchard compatibility: https://github.com/OrchardLinux/orchard/blob/main/docs/compatibility.md
- shairport-sync: https://github.com/mikebrady/shairport-sync
- Sunshine https://github.com/LizardByte/Sunshine, Moonlight https://github.com/moonlight-stream/moonlight-qt

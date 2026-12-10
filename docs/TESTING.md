# Testing Guide: Omarchy AirPlay Receiver

This document describes how to test the AirPlay receiver plugin on real Omarchy machines.

## Prerequisites

Two Omarchy machines on the same network:

- Machine A (sender): has omarchy-airplay installed and enabled
- Machine B (receiver): has this plugin (omarchy-airplay-mirror) installed

Both machines need:

- Avahi daemon running
- Good network connection (wired or 5 GHz WiFi recommended for latency tests)

## Two-Machine End-to-End Test

### Setup Receiver (Machine B)

1. Install dependencies on the receiver machine:

```sh
sudo pacman -S --needed avahi gstreamer gst-plugins-base gst-plugins-good \
  gst-plugins-bad gst-plugin-pipewire gst-plugin-va gst-libav
yay -S --needed uxplay
sudo systemctl enable --now avahi-daemon
```

2. Install the plugin (development checkout):

```sh
git clone <this repo> ~/Work/omarchy-airplay-mirror
cd ~/Work/omarchy-airplay-mirror
ln -s "$PWD" ~/.config/omarchy/plugins/io.github.ne0vo1d.omarchy-airplay-mirror
omarchy plugin enable io.github.ne0vo1d.omarchy-airplay-mirror
omarchy-shell shell rescanPlugins
```

3. Check dependencies:

```sh
bin/omarchy-airplay-mirror-deps
```

All required items should show "ok". Optional hardware decode (vah264dec or nvh264dec) is recommended but not required.

4. Optional: add Hyprland window rules from `hypr/omarchy-airplay-mirror.lua` to your config. The placeholder match in that file needs to be replaced with the real window class after testing.

5. Start the receiver:

```sh
# From the bar widget: click the AirPlay Receiver icon
# Or from a terminal:
bin/omarchy-airplay-mirror-ctl start
```

6. Verify the receiver is running:

```sh
bin/omarchy-airplay-mirror-ctl status
journalctl --user -u omarchy-airplay-mirror -f
```

The status should say "on". The journal should show UxPlay starting with no errors.

### Setup Sender (Machine A)

The sender needs the port pass-through fix from omarchy-airplay issue #17 / PR #18. Until that lands upstream, apply this patch:

1. Find the omarchy-airplay plugin path:

```sh
ls -d ~/.config/omarchy/plugins/*omarchy-airplay* | grep -v mirror
```

2. Apply the port fix (this is a minimal patch based on PR #18):

Edit the script that calls DoubleTake (usually `sender.sh` or similar in the omarchy-airplay plugin) and add `-port $DISCOVERED_PORT` to the doubletake command line, where `DISCOVERED_PORT` is the port number parsed from the Avahi `_airplay._tcp` record.

If you are testing with doubletake directly instead of through the sender plugin, use:

```sh
doubletake -target <receiver-ip> -port 7101 -device-id <your-device-id>
```

(Port 7101 is the default base port 7100 plus 1, which is the AirPlay control port.)

### Test Connection

1. On the sender machine (A), open the omarchy-airplay sender widget or run:

```sh
# Wait a few seconds for Avahi discovery, then check that the receiver appears
avahi-browse -t _airplay._tcp
```

You should see an entry like `<hostname> Omarchy` with the receiver machine's hostname.

2. Start mirroring from the sender machine. The sender plugin should:
   - Discover the receiver via mDNS
   - Parse the port from the `_airplay._tcp` record
   - Call `doubletake -target <ip> -port 7101 ...`

3. On the receiver machine (B), check for:
   - **Connection notice**: an Omarchy notification saying "Incoming mirror from <sender>" should appear on screen.
   - **UxPlay window**: a window should open showing the sender's screen.
   - **Journal logs**: `journalctl --user -u omarchy-airplay-mirror -f` should show "connection request from <sender>".

4. Verify the mirror is working:
   - Move windows on the sender screen and check they appear on the receiver.
   - Play audio on the sender and check it comes out on the receiver.

### Find UxPlay Window Class (Hyprland)

While the mirror is running, on the receiver machine:

```sh
hyprctl clients
```

Look for the UxPlay window in the output. Note the `class` and `title` fields. Example output:

```
Window 56c3f9a2d0 -> UxPlay:
  at: 100,100
  size: 1920,1080
  workspace: 1 (1)
  floating: 0
  monitor: 0
  class: uxplay
  title: <hostname> Omarchy
  ...
```

If the class is `uxplay`, edit `hypr/omarchy-airplay-mirror.lua` and replace the placeholder match with:

```lua
local airplay_receiver = { class = "^uxplay$" }
```

If the class is something else or if the title is more reliable, use that instead. Test that the window rule applies by reloading Hyprland config and starting a new mirror.

### Latency Measurement

To measure end-to-end latency:

1. On the sender machine, open a millisecond clock in fullscreen. You can use:
   - An online millisecond timer (search "millisecond clock online")
   - Or run: `watch -n 0.1 'date +%s%3N'`

2. Set up a camera (phone camera is fine) that can see both screens clearly.

3. Set the camera to high shutter speed (1/500 or faster if possible) to freeze the digits.

4. Take 20 photos of both screens showing the clocks.

5. For each photo, calculate the difference between the sender and receiver clock readings. This is the end-to-end latency.

6. Report:
   - Median latency
   - Worst-case latency
   - Test conditions: wired or WiFi, hardware decode on or off, video sink used

7. Repeat the test with different settings:
   - Hardware decode on (`videoDecoder: vah264dec` or `nvh264dec`) vs software (`videoDecoder: software`)
   - Different video sinks (`waylandsink` vs `glimagesink`)
   - Wired network vs 5 GHz WiFi

Typical results (not yet measured, these are predictions):
- Wired, hardware decode: 100-200 ms
- Wired, software decode: 150-300 ms
- WiFi, hardware decode: 150-300 ms

If latency is above 300 ms consistently, check:
- Network quality (ping time, packet loss)
- CPU load on both machines during decode
- WiFi power saving (disable it: `sudo iwconfig wlan0 power off`)

### Auto-Off Timer Test

The receiver should stop itself after the configured auto-off time (default 60 minutes):

1. Start the receiver with a short timer for testing:

```sh
bin/omarchy-airplay-mirror-ctl start --auto-off 2
```

2. Wait 2 minutes (plus up to 30 seconds for the timer accuracy).

3. Check status:

```sh
bin/omarchy-airplay-mirror-ctl status
```

It should say "off". The journal should show UxPlay stopping.

4. Verify the systemd timer:

```sh
systemctl --user list-timers omarchy-airplay-mirror-autooff.timer
```

After the timer fires, the timer unit should be gone.

### Firewall Helper Test (Optional)

If you use ufw on the receiver:

1. Enable ufw if not already enabled:

```sh
sudo ufw enable
```

2. Add the sender machine's IP:

```sh
bin/omarchy-airplay-mirror-firewall allow 192.168.1.20
```

(Replace `192.168.1.20` with the sender's actual IPv4 address.)

Polkit will ask for your password.

3. Verify the rules:

```sh
bin/omarchy-airplay-mirror-firewall show
```

You should see three rules: TCP 7100:7102, UDP 7100:7102, and UDP 5353, all from that IP.

4. Test that mirroring still works from the allowed IP.

5. Revoke the rules:

```sh
bin/omarchy-airplay-mirror-firewall revoke 192.168.1.20
```

6. Verify they are gone:

```sh
bin/omarchy-airplay-mirror-firewall show
```

### Error Cases to Test

1. **Receiver not running**: Try to connect from the sender when the receiver is off. The sender should fail to discover the receiver or fail to connect.

2. **Port conflict**: Try to start two receivers on the same machine with the same base port. The second one should fail with a clear error.

3. **Missing dependency**: Uninstall uxplay temporarily and try to start the receiver. It should fail with a clear message.

4. **Network isolation**: Put the two machines on different VLANs or disable mDNS. The sender should not discover the receiver.

5. **Stop during mirror**: Stop the receiver while a mirror is active. The sender should notice the connection dropped.

## What to Record from the Test

For each test, note:

1. **Hardware**: CPU, GPU, network interface type
2. **Window class and title**: the exact strings from `hyprctl clients`
3. **Latency**: median and worst case, with conditions
4. **Audio**: does it work, any sync issues
5. **Errors**: any errors in the receiver journal or sender output
6. **Connection notice**: did the notification appear, was it visible
7. **Hyprland window behaviour**: floating or tiled, fullscreen, did the window rule apply

## Checklist for Phase 1 MVP Verification

After running the tests above, check:

- [ ] Receiver on demand: start/stop/toggle work from bar widget and service
- [ ] Auto-off timer stops the receiver after the configured time
- [ ] Dependency check lists missing packages clearly
- [ ] Firewall helper opens and closes rules correctly
- [ ] Connection notice appears when a sender connects
- [ ] Settings (name, port, sinks, decoder, fullscreen) are wired through to UxPlay
- [ ] UxPlay window class and title are known and documented
- [ ] Hyprland window rule match is updated with the real class or title
- [ ] Latency is measured and documented

## Untested on Real Machines

Until this list is empty, the README and PLAN.md should say "not yet tested on a real Omarchy machine" or similar.

What needs testing:

- [ ] UxPlay window on Hyprland: class, title, fullscreen behaviour
- [ ] Hardware decode: does vah264dec or nvh264dec work, is it faster
- [ ] Audio end to end: does pipewiresink work, any sync issues
- [ ] Latency: actual numbers with wired and WiFi
- [ ] Connection notice: does it appear without `-d`, is it timely
- [ ] Bar widget: does omarchy-shell load it, does the icon work
- [ ] Service IPC: does the service load, can keybindings call toggle/status
- [ ] Firewall rules: do they persist, do they work with real traffic
- [ ] Auto-off: does the timer fire, does it survive sleep/resume

Once all items are tested, update the README to remove the "not yet tested" disclaimer and list what was verified.

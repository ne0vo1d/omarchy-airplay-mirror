import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// Minimal bar toggle for the AirPlay receiver. Click to turn it on or off.
// The receiver is off by default and turns itself off after the auto-off time.
//
// Status: experimental scaffold. No panel yet (Phase 2): settings come from
// the widget settings in Omarchy, and errors are shown as a notification.
BarWidget {
  id: root
  moduleName: "io.github.ne0vo1d.omarchy-airplay-mirror"

  // Own service, looked up through the plugin-scoped shell API. Not yet
  // verified against a running omarchy-shell.
  readonly property var receiver: root.bar && root.bar.shell && typeof root.bar.shell.serviceFor === "function"
    ? root.bar.shell.serviceFor(root.moduleName) : null
  readonly property bool receiving: receiver ? receiver.active === true : false
  readonly property bool busy: receiver ? receiver.busy === true : false

  function boolSetting(key, fallback) {
    var value = root.setting(key, fallback)
    if (typeof value === "boolean") return value
    return String(value).toLowerCase() === "true"
  }

  function options() {
    return {
      receiverName: String(root.setting("receiverName", "")),
      basePort: parseInt(root.setting("basePort", 7100), 10),
      autoOffMinutes: parseInt(root.setting("autoOffMinutes", 60), 10),
      videoSink: String(root.setting("videoSink", "waylandsink")),
      fullscreen: root.boolSetting("fullscreen", false),
      videoDecoder: String(root.setting("videoDecoder", "auto")),
      audioSink: String(root.setting("audioSink", "pipewiresink"))
    }
  }

  function notify(title, message) {
    Quickshell.execDetached(["omarchy-notification-send", "-g", "󰐨", title, message])
  }

  function toggleReceiver() {
    if (!root.receiver) {
      root.notify("AirPlay Receiver", "Receiver service is not loaded. Check that the plugin is enabled.")
      return
    }
    root.receiver.toggle(root.options())
  }

  Connections {
    target: root.receiver
    ignoreUnknownSignals: true
    function onLastErrorChanged() {
      if (root.receiver && root.receiver.lastError !== "")
        root.notify("AirPlay Receiver", root.receiver.lastError)
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰐨"
    active: root.receiving
    dimmed: !root.receiving
    slotSize: Style.bar.statusSlot
    fontSize: Style.font.icon
    tooltipText: root.busy
      ? "AirPlay receiver: working..."
      : root.receiving
        ? "AirPlay receiver on: " + root.receiver.receiverName + ". Click to turn off."
        : "AirPlay receiver off. Click to turn on."
    onPressed: function(mouseButton) {
      root.toggleReceiver()
    }
  }
}

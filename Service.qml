import QtQuick
import Quickshell
import Quickshell.Io

// Headless service for the AirPlay receiver.
//
// It owns the receiver state and the IPC commands, so keybindings work even
// when the bar widget is not on the bar. All real work happens in
// bin/omarchy-airplay-mirror-ctl, which drives a systemd user unit.
//
// Status: experimental scaffold. Not yet loaded in a real omarchy-shell.
Item {
  id: root

  // Injected by omarchy-shell.
  property var shell: null

  readonly property string pluginId: "io.github.ne0vo1d.omarchy-airplay-mirror"
  readonly property string ctlPath: String(Qt.resolvedUrl("bin/omarchy-airplay-mirror-ctl")).replace(/^file:\/\//, "")

  property bool active: false
  property bool busy: false
  property string receiverName: ""
  property int basePort: 7100
  property int autoOffMinutes: 60
  property string lastError: ""

  function refresh() {
    if (statusProcess.running) return
    statusProcess.running = true
  }

  // options: plain object of widget settings, or null to reuse the saved config.
  function start(options) {
    if (root.busy) return "busy"
    var cmd = [root.ctlPath, "start"]
    if (options) {
      if (options.receiverName) cmd.push("--name", String(options.receiverName))
      if (options.basePort) cmd.push("--port", String(options.basePort))
      if (options.autoOffMinutes !== undefined) cmd.push("--auto-off", String(options.autoOffMinutes))
      if (options.videoSink) cmd.push("--video-sink", String(options.videoSink))
      if (options.fullscreen !== undefined) cmd.push("--fullscreen", options.fullscreen ? "1" : "0")
      if (options.videoDecoder) cmd.push("--decoder", String(options.videoDecoder))
      if (options.audioSink) cmd.push("--audio-sink", String(options.audioSink))
    }
    root.lastError = ""
    root.busy = true
    actionProcess.command = cmd
    actionProcess.running = true
    return "starting"
  }

  function stop() {
    if (root.busy) return "busy"
    root.busy = true
    actionProcess.command = [root.ctlPath, "stop"]
    actionProcess.running = true
    return "stopping"
  }

  function toggle(options) {
    return root.active ? root.stop() : root.start(options)
  }

  function statusText() {
    if (root.active) return "on: " + root.receiverName + " (base port " + root.basePort + ")"
    return "off"
  }

  Component.onCompleted: refresh()

  // A cheap poll keeps the state honest when the auto-off timer or
  // systemctl stops the receiver outside the shell.
  Timer {
    interval: 5000
    repeat: true
    running: true
    onTriggered: root.refresh()
  }

  Process {
    id: statusProcess
    command: [root.ctlPath, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var fields = String(text).trim().split("\t")
        root.active = fields[0] === "on"
        if (fields.length >= 4) {
          root.receiverName = fields[1]
          root.basePort = parseInt(fields[2], 10) || 7100
          root.autoOffMinutes = parseInt(fields[3], 10) || 0
        }
      }
    }
  }

  Process {
    id: actionProcess
    property string errText: ""
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: actionProcess.errText = text }
    onExited: function(code) {
      root.busy = false
      if (code !== 0) root.lastError = String(actionProcess.errText).trim() || ("helper exited with code " + code)
      actionProcess.errText = ""
      root.refresh()
    }
  }

  IpcHandler {
    target: "io.github.ne0vo1d.omarchy-airplay-mirror"
    function start(): string { return root.start(null) }
    function stop(): string { return root.stop() }
    function toggle(): string { return root.toggle(null) }
    function status(): string { return root.statusText() }
  }
}

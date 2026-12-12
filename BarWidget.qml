import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui

// FortiVPN — shows the openfortivpn tunnel state and toggles it.
//
// The VPN runs as the openfortivpn-saml.service system unit (see
// scripts/install-system); this widget only asks scripts/fortivpn-ctl to
// start, stop or report on it, so the tunnel survives shell reloads.
//
//   left click   connect (opens the SAML login page) / disconnect
//   right click  open the login page again while connecting
BarWidget {
  id: root
  moduleName: "fortivpn.bar"

  readonly property string ctlPath: decodeURIComponent(Qt.resolvedUrl("scripts/fortivpn-ctl").toString().replace(/^file:\/\//, ""))

  // disconnected | connecting | connected | disconnecting | failed | missing | unknown
  property string vpnState: "unknown"
  property string vpnAddress: ""

  readonly property bool busy: vpnState === "connecting" || vpnState === "disconnecting"
  readonly property bool down: vpnState === "disconnected" || vpnState === "missing" || vpnState === "unknown"

  // The theme's own green (color2 / green in colors.toml), so "connected"
  // follows the theme. The shell palette has no green role of its own.
  property color connectedColor: "#9ece6a"

  function loadGreen(text) {
    var m = /^\s*(?:green|color2)\s*=\s*["']?(#[0-9a-fA-F]{6})/m.exec(String(text))
    if (m)
      root.connectedColor = m[1]
  }

  FileView {
    id: themeColors
    path: Color.currentThemePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadGreen(text())
    onFileChanged: reload()
  }

  // A theme switch repoints the theme directory, which a file watch does not
  // always see; the palette changing is the reliable signal.
  Connections {
    target: Color
    function onForegroundChanged() { themeColors.reload() }
    function onAccentChanged() { themeColors.reload() }
  }

  function run(verb) {
    action.command = [root.ctlPath, verb]
    action.running = true
    poll.interval = 1000
    statusProc.running = true
  }

  function toggle() {
    if (action.running)
      return
    if (vpnState === "connected" || vpnState === "connecting")
      run("disconnect")
    else
      run("connect")
  }

  function tooltip() {
    switch (vpnState) {
    case "connected": return "FortiVPN connected" + (vpnAddress ? " — " + vpnAddress : "") + "\nClick to disconnect"
    case "connecting": return "FortiVPN waiting for login…\nClick to cancel · right-click to reopen login page"
    case "disconnecting": return "FortiVPN disconnecting…"
    case "failed": return "FortiVPN failed — click to retry\njournalctl -u openfortivpn-saml"
    case "missing": return "FortiVPN not set up\nRun scripts/install-system with sudo"
    default: return "FortiVPN disconnected\nClick to connect"
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // omarchy-shell fortivpn.bar toggle   (for a keybinding)
  IpcHandler {
    target: "fortivpn.bar"
    function toggle(): void { root.toggle() }
    function connect(): void { if (!action.running) root.run("connect") }
    function disconnect(): void { if (!action.running) root.run("disconnect") }
  }

  Process {
    id: action
    onExited: statusProc.running = true
  }

  Process {
    id: statusProc
    command: [root.ctlPath, "status"]
    stdout: SplitParser {
      onRead: function (line) {
        var parts = String(line).split("\t")
        var s = parts[0]
        if (["disconnected", "connecting", "connected", "disconnecting", "failed", "missing"].indexOf(s) < 0)
          return
        root.vpnState = s
        root.vpnAddress = /^[0-9.]{7,15}$/.test(parts[1] || "") ? parts[1] : ""
      }
    }
  }

  // Poll quickly while something is changing, slowly otherwise.
  Timer {
    id: poll
    interval: 3000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: {
      if (!statusProc.running)
        statusProc.running = true
      interval = root.busy || action.running ? 1000 : 3000
    }
  }

  TextMetrics {
    id: labelMetrics
    font.family: button.fontFamily
    font.pixelSize: button.fontSize
    text: button.text
  }

  // Breathe while waiting for login or tearing down; constant motion, so
  // linear. It animates this wrapper, not the button, because the button binds
  // its own opacity for the dimmed state and an animation would break that.
  Item {
    id: pulse
    anchors.fill: parent

    SequentialAnimation on opacity {
      running: root.busy && Style.duration(700) > 0
      loops: Animation.Infinite
      alwaysRunToEnd: true
      NumberAnimation { to: 0.35; duration: Style.duration(700) }
      NumberAnimation { to: 1.0; duration: Style.duration(700) }
    }

    WidgetButton {
      id: button
      anchors.fill: parent
      bar: root.bar
      // Shape says the state even without colour: shield-check when connected,
      // crossed-out shield when down or failed, the VPN glyph while changing.
      text: String.fromCodePoint(root.vpnState === "connected" ? 0xF0565      // nf-md-shield_check
                                 : root.busy ? 0xF0582                         // nf-md-vpn
                                 : 0xF099E)                                    // nf-md-shield_off_outline
      foreground: root.vpnState === "connected" ? root.connectedColor
                  : (root.bar ? root.bar.barForeground : Color.foreground)
      tooltipText: root.tooltip()
      textRotation: root.vertical ? 90 : 0
      fixedHeight: root.vertical ? Math.round(labelMetrics.width + Style.spaceReal(8.5) * 2) : -1
      dimmed: root.down
      active: root.vpnState === "failed"

      onPressed: function (mouseButton) {
        if (mouseButton === Qt.LeftButton)
          root.toggle()
        else if (mouseButton === Qt.RightButton && root.vpnState === "connecting")
          root.run("login")
      }
    }
  }
}

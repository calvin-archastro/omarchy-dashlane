import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "Model.js" as Model

Item {
  id: root

  property bool installed: false
  property bool loggedIn: false
  property bool locked: true
  property string account: ""
  property string statusText: "Checking…"
  property var catalog: []
  property string query: ""
  property string actionStatus: ""
  property string lastError: ""
  property bool refreshing: false
  property bool listing: false
  property bool copying: false
  property bool alive: true
  property bool poll: false
  property string generatedPassword: ""
  property string lastCopied: ""
  property int genLength: 20
  property bool genSymbols: true

  readonly property bool ready: installed && loggedIn && !locked
  readonly property bool searching: listing && catalog.length === 0
  readonly property var items: Model.filterItems(catalog, query, 80)
  readonly property bool busy: statusProcess.running || listProcess.running || copyProcess.running || generateProcess.running
  readonly property string helperPath: {
    var url = Qt.resolvedUrl("vault.py")
    return String(url).replace(/^file:\/\//, "")
  }

  function refresh() {
    if (!alive || statusProcess.running) return
    refreshing = true
    statusProcess.command = ["python3", helperPath, "status"]
    statusProcess.running = true
  }

  function applyStatus(raw) {
    var parsed = Model.parseStatus(raw)
    installed = parsed.installed
    loggedIn = parsed.loggedIn
    locked = parsed.locked
    account = parsed.login
    statusText = parsed.statusText
    lastError = parsed.ok ? "" : (parsed.statusText || "Status failed")
  }

  function search(text) {
    query = String(text || "")
  }

  function loadCatalog(force) {
    if (!alive || listProcess.running || helperPath.indexOf("vault.py") < 0) return
    listing = true
    lastError = ""
    var args = ["python3", helperPath, "list"]
    if (force) args.push("--refresh")
    listProcess.command = args
    listProcess.running = true
  }

  function ensureCatalog() {
    if (catalog.length === 0) loadCatalog(false)
  }

  function copyField(item, field) {
    if (!item || !item.id || copyProcess.running) return
    copying = true
    actionStatus = field === "password" ? "Copying password…" : "Copying " + field + "…"
    copyProcess.command = ["python3", helperPath, "copy", String(item.id), field]
    copyProcess.running = true
  }

  function clearGenerated() {
    generatedPassword = ""
  }

  function generatePassword() {
    if (generateProcess.running || helperPath.indexOf("vault.py") < 0) return
    generateProcess.command = [
      "python3", helperPath, "generate",
      String(genLength),
      genSymbols ? "1" : "0"
    ]
    generateProcess.running = true
  }

  function copyText(text, label) {
    if (!text || copyProcess.running) return
    copying = true
    actionStatus = label || "Copying…"
    copyProcess.stdinEnabled = true
    copyProcess.secret = String(text)
    copyProcess.command = ["python3", helperPath, "copy-text"]
    copyProcess.running = true
  }

  function armClipboardClear(text) {
    lastCopied = String(text || "")
    clipboardExpiry.restart()
  }

  function copyGenerated() {
    if (!generatedPassword) {
      generatePassword()
      return
    }
    copyText(generatedPassword, "Copied generated password")
  }

  function saveLogin(site, username) {
    if (!generatedPassword) {
      generatePassword()
      return
    }
    copyText(generatedPassword, "Password copied — paste it in Dashlane")
    openWebApp()
  }

  function openWebApp() {
    Quickshell.execDetached(["omarchy-launch-webapp", "https://app.dashlane.com/"])
  }

  function openSetup() {
    if (!installed) {
      Quickshell.execDetached(["omarchy-launch-webapp", "https://cli.dashlane.com/install"])
      return
    }
    Quickshell.execDetached([
      "omarchy-launch-tui",
      "bash",
      "-lc",
      "command -v dcli >/dev/null && dcli sync || ~/.local/bin/dcli sync; echo; read -n1 -s -p 'Press any key to close'"
    ])
  }

  Component.onDestruction: {
    alive = false
    statusProcess.running = false
    listProcess.running = false
    copyProcess.running = false
    generateProcess.running = false
    clipboardClear.running = false
  }

  Timer {
    id: actionStatusTimer
    interval: 2400
    repeat: false
    onTriggered: root.actionStatus = ""
  }

  Timer {
    id: clipboardExpiry
    interval: 30000
    repeat: false
    onTriggered: {
      if (!root.alive || root.lastCopied === "") return
      clipboardClear.stdinEnabled = true
      clipboardClear.secret = root.lastCopied
      root.lastCopied = ""
      clipboardClear.command = ["python3", helperPath, "clear-clipboard-if"]
      clipboardClear.running = true
    }
  }

  Timer {
    interval: 2000
    running: true
    repeat: false
    onTriggered: if (root.alive) root.refresh()
  }

  Timer {
    interval: 45000
    running: root.poll && root.alive
    repeat: true
    triggeredOnStart: false
    onTriggered: root.refresh()
  }

  Process {
    id: statusProcess
    running: false
    command: []
    stdout: StdioCollector {
      id: statusStdout
      waitForEnd: true
    }
    onExited: function() {
      if (!root.alive) return
      root.refreshing = false
      root.applyStatus(statusStdout.text)
      if (root.ready && root.catalog.length === 0) root.loadCatalog(false)
    }
  }

  Process {
    id: listProcess
    running: false
    command: []
    stdout: StdioCollector {
      id: listStdout
      waitForEnd: true
    }
    onExited: function() {
      if (!root.alive) return
      root.listing = false
      var parsed = Model.parseSearch(listStdout.text)
      root.applyStatus(JSON.stringify(parsed.status))
      if (parsed.items.length > 0 || parsed.ok) root.catalog = parsed.items
      root.lastError = parsed.ok ? parsed.error : (parsed.error || "Could not read vault")
    }
  }

  Process {
    id: generateProcess
    running: false
    command: []
    stdout: StdioCollector {
      id: generateStdout
      waitForEnd: true
    }
    onExited: function() {
      if (!root.alive) return
      var parsed = Model.parseCopy(generateStdout.text)
      if (parsed.password) root.generatedPassword = parsed.password
      if (!parsed.ok) {
        root.lastError = parsed.message || "Could not generate password"
        actionStatusTimer.restart()
      }
    }
  }

  Process {
    id: copyProcess
    running: false
    command: []
    property string secret: ""
    stdinEnabled: true
    stdout: StdioCollector {
      id: copyStdout
      waitForEnd: true
    }
    onStarted: {
      if (secret !== "") {
        write(secret)
        root.armClipboardClear(secret)
        secret = ""
      }
      stdinEnabled = false
    }
    onExited: function() {
      if (!root.alive) return
      root.copying = false
      var parsed = Model.parseCopy(copyStdout.text)
      root.actionStatus = parsed.message
      if (!parsed.ok) root.lastError = parsed.message
      else root.lastError = ""
      actionStatusTimer.restart()
    }
  }

  Process {
    id: clipboardClear
    running: false
    command: []
    property string secret: ""
    stdinEnabled: true
    onStarted: {
      write(secret)
      secret = ""
      stdinEnabled = false
    }
  }
}

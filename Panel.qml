import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "cgrunewald.dashlane"
  ipcTarget: "cgrunewald.dashlane"
  manageIpc: false

  property string focusSection: "setup"
  property int itemIndex: 0
  property bool cursorActive: false
  property string searchText: ""
  property string mode: "search"
  property string newSite: ""
  property string newUser: ""
  property bool passwordRevealed: false

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color urgent: bar ? bar.urgent : Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string icon: {
    if (!vault.installed) return "󰌾"
    if (!vault.loggedIn) return "󰌾"
    if (vault.locked) return "󰌾"
    return "󰌋"
  }
  readonly property color barIconColor: vault.ready ? barForeground : Qt.darker(barForeground, 1.55)
  readonly property string heroMeta: {
    if (!vault.installed) return "Install the Dashlane CLI"
    if (!vault.loggedIn) return "Sign in with dcli sync"
    if (vault.locked) return "Vault locked"
    return "Unlocked"
  }

  function ensureCursor() {
    if (!vault.ready) {
      focusSection = "setup"
      itemIndex = 0
      return
    }
    if (vault.items.length === 0) {
      focusSection = "search"
      itemIndex = 0
      return
    }
    if (focusSection !== "items" && focusSection !== "search") focusSection = "items"
    if (itemIndex >= vault.items.length) itemIndex = Math.max(0, vault.items.length - 1)
    if (itemIndex < 0) itemIndex = 0
  }

  function moveCursor(dy) {
    cursorActive = true
    ensureCursor()
    if (dy === 0) return
    if (focusSection === "setup") return
    if (focusSection === "search") {
      if (dy > 0 && vault.items.length > 0) {
        focusSection = "items"
        itemIndex = 0
        scrollCursorIntoView()
      }
      return
    }
    if (focusSection === "items") {
      if (dy < 0 && itemIndex === 0) {
        focusSection = "search"
        return
      }
      itemIndex = Math.max(0, Math.min(vault.items.length - 1, itemIndex + dy))
      scrollCursorIntoView()
    }
  }

  function activateCursor() {
    ensureCursor()
    if (focusSection === "setup") vault.openSetup()
    else if (focusSection === "items") copySelected("password")
  }

  function setMode(value) {
    if (root.mode === value) return
    root.mode = value
    if (value === "generate" && !vault.generatedPassword)
      vault.generatePassword()
    if (value === "search") searchField.forceActiveFocus()
  }

  function copySelected(field) {
    if (vault.items.length === 0) return
    var item = vault.items[Math.max(0, Math.min(itemIndex, vault.items.length - 1))]
    vault.copyField(item, field)
  }

  function setItemCursor(index) {
    cursorActive = true
    focusSection = "items"
    itemIndex = index
    scrollCursorIntoView()
  }

  function scrollItemIntoView(item) {
    if (!panelFlick || !item) return
    Qt.callLater(function() {
      if (!item) return
      var margin = Style.space(6)
      var point = item.mapToItem(panelFlick.contentItem, 0, 0)
      var top = point.y
      var bottom = top + item.height
      var viewTop = panelFlick.contentY
      var viewBottom = viewTop + panelFlick.height
      var maxY = Math.max(0, panelFlick.contentHeight - panelFlick.height)
      if (top < viewTop + margin) panelFlick.contentY = Math.max(0, top - margin)
      else if (bottom > viewBottom - margin) panelFlick.contentY = Math.min(maxY, bottom + margin - panelFlick.height)
    })
  }

  function scrollCursorIntoView() {
    if (focusSection === "items" && itemColumn && itemIndex >= 0 && itemIndex < itemColumn.children.length)
      scrollItemIntoView(itemColumn.children[itemIndex])
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: {
    vault.poll = opened
    if (opened) {
      cursorActive = false
      searchText = ""
      if (panelFlick) panelFlick.contentY = 0
      vault.refresh()
      vault.ensureCatalog()
      vault.search("")
      if (mode === "generate" && !vault.generatedPassword) vault.generatePassword()
      Qt.callLater(function() {
        if (!vault.ready) keyCatcher.forceActiveFocus()
        else if (mode === "search") searchField.forceActiveFocus()
        else keyCatcher.forceActiveFocus()
      })
      return
    }
    vault.clearGenerated()
    root.passwordRevealed = false
  }

  onSearchTextChanged: itemIndex = 0
  onItemIndexChanged: scrollCursorIntoView()

  Service {
    id: vault
  }

  Connections {
    target: vault
    function onItemsChanged() { root.ensureCursor() }
    function onReadyChanged() { root.ensureCursor() }
  }

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { vault.refresh(); return "ok" }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.icon
    foreground: root.barIconColor
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) vault.openWebApp()
      else if (buttonCode === Qt.MiddleButton) {
        vault.refresh()
        if (vault.ready) vault.loadCatalog(true)
      } else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(560))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: searchField.activeFocus || siteField.activeFocus || userField.activeFocus
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        root.moveCursor(dy)
      }
      onActivateRequested: {
        if (root.cursorActive) root.activateCursor()
      }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (searchField.activeFocus) return
        if (t === "r" || t === "R") vault.refresh()
        else if (t === "w" || t === "W") vault.openWebApp()
        else if (t === "/") {
          root.setMode("search")
        } else if (t === "g" || t === "G" || t === "n" || t === "N") {
          root.setMode("generate")
        }
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          spacing: Style.space(12)

          PanelHero {
            width: parent.width
            title: "Dashlane"
            meta: root.heroMeta
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: vault.ready ? 1.0 : 0.55
            iconComponent: Component {
              Text {
                text: root.icon
                color: vault.ready ? root.foreground : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }
          }

          SetupButton {
            visible: !vault.ready
            width: parent.width
          }

          TabBar {
            id: tabs
            visible: vault.ready
            width: parent.width
            currentIndex: root.mode === "generate" ? 1 : 0
            background: Item {
              implicitHeight: Style.space(34)
              Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: root.foreground
                opacity: 0.12
              }
            }
            onCurrentIndexChanged: root.setMode(currentIndex === 1 ? "generate" : "search")

            DashTab { text: "Search" }
            DashTab { text: "New" }
          }

          Text {
            visible: vault.actionStatus !== "" || vault.lastError !== ""
            width: parent.width
            text: vault.actionStatus !== "" ? vault.actionStatus : vault.lastError
            textFormat: Text.PlainText
            color: vault.lastError !== "" && vault.actionStatus === "" ? root.urgent : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          StackLayout {
            visible: vault.ready
            width: parent.width
            currentIndex: root.mode === "generate" ? 1 : 0

            Column {
              width: parent.width
              spacing: Style.space(10)

            TextField {
              id: searchField
              width: parent.width
              foreground: root.foreground
              placeholderText: "Search title, user, email, or site"
              text: root.searchText
              onTextChanged: {
                root.searchText = text
                vault.search(text)
              }
              onActiveFocusChanged: if (activeFocus) {
                root.cursorActive = true
                root.focusSection = "search"
              }
              Keys.onDownPressed: {
                if (vault.items.length > 0) {
                  root.focusSection = "items"
                  root.itemIndex = 0
                  root.cursorActive = true
                  keyCatcher.forceActiveFocus()
                }
              }
              Keys.onEscapePressed: root.close()
            }

            PanelSectionHeader {
              text: vault.searching
                ? "LOADING VAULT"
                : ("LOGINS" + (vault.catalog.length ? "  " + vault.items.length + "/" + vault.catalog.length : ""))
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Text {
              visible: !vault.searching && vault.items.length === 0
              width: parent.width
              text: vault.searching
                ? "Decrypting local vault…"
                : (root.searchText === "" ? "No logins in the local vault." : "No matches.")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
            }

            Column {
              id: itemColumn
              visible: vault.items.length > 0
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: vault.items
                LoginRow {
                  required property var modelData
                  required property int index
                  width: itemColumn.width
                  item: modelData
                  rowIndex: index
                }
              }
            }
          }

            Column {
              width: parent.width
              spacing: Style.space(10)

            PanelSectionHeader {
              text: "PASSWORD"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Row {
              width: parent.width
              spacing: Style.space(8)

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: vault.genLength + " chars"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                width: Style.space(70)
              }

              PanelSlider {
                id: lengthSlider
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Style.space(78)
                bar: root.bar
                minimum: 12
                maximum: 40
                step: 1
                integer: true
                value: vault.genLength
                onReleased: function(v) {
                  vault.genLength = Math.round(v)
                  vault.generatePassword()
                }
              }
            }

            Toggle {
              width: parent.width
              foreground: root.foreground
              fontFamily: root.fontFamily
              label: "Symbols"
              description: "Include !@#$%^&* and similar"
              checked: vault.genSymbols
              onClicked: {
                vault.genSymbols = !vault.genSymbols
                vault.generatePassword()
              }
            }

            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              TextField {
                Layout.fillWidth: true
                foreground: root.foreground
                readOnly: true
                password: !root.passwordRevealed
                text: vault.generatedPassword
                placeholderText: "Generate a password"
              }

              PanelActionButton {
                iconText: root.passwordRevealed ? "󰈉" : "󰈈"
                tooltipText: root.passwordRevealed ? "Hide" : "Show"
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.passwordRevealed = !root.passwordRevealed
              }

              PanelActionButton {
                iconText: "󰑐"
                tooltipText: "Regenerate"
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: vault.generatePassword()
              }

              PanelActionButton {
                iconText: "󰆏"
                tooltipText: "Copy password"
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: vault.copyGenerated()
              }
            }

            PanelSectionHeader {
              text: "SAVE LOGIN"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Text {
              width: parent.width
              text: "Dashlane’s CLI is read-only, so this copies the password and opens the web app to save it."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            TextField {
              id: siteField
              width: parent.width
              foreground: root.foreground
              placeholderText: "Website"
              text: root.newSite
              onTextChanged: root.newSite = text
              Keys.onEscapePressed: root.close()
            }

            TextField {
              id: userField
              width: parent.width
              foreground: root.foreground
              placeholderText: "Username or email"
              text: root.newUser
              onTextChanged: root.newUser = text
              Keys.onEscapePressed: root.close()
            }

            Button {
              width: parent.width
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              text: "Copy password & open Dashlane"
              enabled: vault.generatedPassword !== ""
              onClicked: vault.saveLogin(root.newSite, root.newUser)
            }
          }
          }
        }
      }
    }
  }

  component DashTab: TabButton {
    width: tabs.count > 0 ? tabs.width / tabs.count : implicitWidth
    focusPolicy: Qt.NoFocus
    font.family: root.fontFamily
    font.pixelSize: Style.font.subtitle
    font.bold: checked
    padding: Style.space(8)
    contentItem: Text {
      text: parent.text
      font: parent.font
      color: parent.checked ? root.foreground : root.dim
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
    }
    background: Item {
      implicitHeight: Style.space(34)
      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 2
        radius: 1
        color: root.foreground
        opacity: parent.parent.checked ? 1 : 0
      }
    }
  }

  component SetupButton: CursorSurface {
    id: setupButton
    hasCursor: root.cursorActive && root.focusSection === "setup"
    foreground: root.foreground
    implicitHeight: setupRow.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: {
        root.cursorActive = true
        root.focusSection = "setup"
      }
      onClicked: vault.openSetup()
    }

    RowLayout {
      id: setupRow
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        text: "󰌆"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          text: vault.installed ? (vault.locked ? "Unlock Dashlane" : "Sign in to Dashlane") : "Install Dashlane CLI"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          text: vault.installed ? "Opens a terminal for dcli sync" : "Official CLI is required for vault access"
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }
  }

  component LoginRow: CursorSurface {
    id: loginRow
    property var item: null
    property int rowIndex: 0
    readonly property string titleText: item ? String(item.title || "Untitled") : "Untitled"

    hasCursor: root.cursorActive && root.focusSection === "items" && root.itemIndex === rowIndex
    foreground: root.foreground
    implicitHeight: loginContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.setItemCursor(loginRow.rowIndex)
      onClicked: vault.copyField(loginRow.item, "password")
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        text: "󰌆"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.icon
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        id: loginContent
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          text: loginRow.titleText
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          text: Model.itemMeta(loginRow.item)
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      PanelActionButton {
        iconText: "󰀉"
        tooltipText: "Copy username"
        foreground: root.foreground
        fontFamily: root.fontFamily
        visible: !!(loginRow.item && loginRow.item.login)
        onClicked: vault.copyField(loginRow.item, "login")
      }

      PanelActionButton {
        iconText: "󰥔"
        tooltipText: "Copy OTP"
        foreground: root.foreground
        fontFamily: root.fontFamily
        visible: !!(loginRow.item && loginRow.item.hasOtp)
        onClicked: vault.copyField(loginRow.item, "otp")
      }
    }
  }
}

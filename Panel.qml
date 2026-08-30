import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.adamritter.kitty-live-config"
  ipcTarget: "io.github.adamritter.kitty-live-config"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string configDir: Quickshell.env("HOME") + "/.config/kitty"
  readonly property string mainConfigPath: configDir + "/kitty.conf"
  readonly property string liveConfigPath: configDir + "/kitty-live.conf"
  readonly property string hyprConfigDir: Quickshell.env("HOME") + "/.config/hypr"
  readonly property string hyprLiveConfigPath: hyprConfigDir + "/kitty-live-config.lua"
  readonly property string hyprMainConfigPath: hyprConfigDir + "/hyprland.lua"
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ("/run/user/" + Quickshell.env("UID"))

  property real opacityValue: 0.5
  property int blurValue: 0
  property real compositorActiveOpacity: 1.0
  property real compositorInactiveOpacity: 1.0
  property bool compositorBypass: true
  property bool compositorBlur: true
  property var kittyWindowAddresses: []
  property var hyprCommandQueue: []
  property real fontValue: 9
  property int paddingValue: 14
  property int marginValue: 0
  property string kittyFontFamily: "JetBrainsMono Nerd Font"
  property var fontOptions: []
  property color backgroundColor: "#0c0d10"
  property real hueValue: 0
  property real saturationValue: 0
  property real brightnessValue: 0.06
  property bool loading: true
  property bool initialized: false
  property bool pendingApply: false
  property string pendingKey: ""
  property var kittySockets: []
  property var commandQueue: []
  property var deferredArgs: null
  property bool commandBatchFailed: false
  property string statusText: "Reading Kitty settings…"

  function open() {
    controller.show()
    if (!socketScan.running) socketScan.running = true
    if (fontOptions.length === 0 && !fontScan.running) fontScan.running = true
    if (!initialized && !refreshProcess.running) refreshProcess.running = true
    if (!hyprClientScan.running) hyprClientScan.running = true
  }
  function close() { controller.hide() }
  function toggle() { opened ? close() : open() }

  function scheduleApply(key) {
    if (loading) return
    pendingApply = true
    pendingKey = key
    applyTimer.restart()
  }

  function scheduleCompositorApply() {
    if (loading) return
    compositorApplyTimer.restart()
  }

  function applyCompositor() {
    if (kittyWindowAddresses.length === 0) {
      if (!hyprClientScan.running) hyprClientScan.running = true
      return
    }
    var active = compositorBypass ? "1.0" : compositorActiveOpacity.toFixed(2)
    var inactive = compositorBypass ? "1.0" : compositorInactiveOpacity.toFixed(2)
    var next = hyprCommandQueue.slice()
    for (var i = 0; i < kittyWindowAddresses.length; i++) {
      var target = "address:" + kittyWindowAddresses[i]
      next.push(hyprSetPropArgs(target, "opacity_override", "true"))
      next.push(hyprSetPropArgs(target, "opacity_inactive_override", "true"))
      next.push(hyprSetPropArgs(target, "opacity", active))
      next.push(hyprSetPropArgs(target, "opacity_inactive", inactive))
      next.push(hyprSetPropArgs(target, "no_blur", compositorBlur ? "false" : "true"))
    }
    hyprCommandQueue = next
    runNextHyprCommand()
    statusText = "Applying compositor settings…"
  }

  function hyprSetPropArgs(target, prop, value) {
    var expression = "hl.dsp.window.set_prop({ window = \"" + target
      + "\", prop = \"" + prop + "\", value = \"" + value + "\" })"
    return ["hyprctl", "dispatch", expression]
  }

  function isKittyClient(client) {
    var appClass = String(client.class).toLowerCase()
    return appClass === "kitty" || appClass === "org.omarchy.codex"
  }

  function runNextHyprCommand() {
    if (hyprProcess.running || hyprCommandQueue.length === 0) return
    var next = hyprCommandQueue.slice()
    hyprProcess.command = next.shift()
    hyprCommandQueue = next
    hyprProcess.running = true
  }

  function startApply() {
    pendingApply = false
    var value = pendingKey === "opacity" ? opacityValue.toFixed(2)
              : pendingKey === "blur" ? String(blurValue)
              : pendingKey === "font" ? fontValue.toFixed(1)
              : pendingKey === "padding" ? String(paddingValue)
              : pendingKey === "margin" ? String(marginValue)
              : pendingKey === "fontFamily" ? kittyFontFamily
              : String(backgroundColor)
    var args = []
    if (pendingKey === "opacity") args = ["set-background-opacity", "--all", value]
    else if (pendingKey === "font") args = ["set-font-size", "--all", value]
    else if (pendingKey === "padding") args = ["set-spacing", "--all", "--configured", "padding=" + value]
    else if (pendingKey === "margin") args = ["set-spacing", "--all", "--configured", "margin=" + value]
    else if (pendingKey === "background") args = ["set-colors", "--all", "--configured", "background=" + value]
    else args = configArgs()
    enqueueForSockets(args)
    statusText = "Applying live…"
  }

  function configArgs() {
    return ["load-config",
      "-o", "background_blur=" + blurValue,
      "-o", "background_opacity=" + opacityValue.toFixed(2),
      "-o", "font_size=" + fontValue.toFixed(1),
      "-o", "window_padding_width=" + paddingValue,
      "-o", "window_margin_width=" + marginValue,
      "-o", "background=" + String(backgroundColor),
      "-o", "font_family=" + kittyFontFamily]
  }

  function setBackgroundFromHsv() {
    backgroundColor = Qt.hsva(hueValue, saturationValue, brightnessValue, 1)
    scheduleApply("background")
  }

  function loadBackground(hex) {
    backgroundColor = hex
    hueValue = backgroundColor.hsvHue < 0 ? 0 : backgroundColor.hsvHue
    saturationValue = backgroundColor.hsvSaturation
    brightnessValue = backgroundColor.hsvValue
  }

  function enqueueForSockets(args) {
    if (kittySockets.length === 0) {
      deferredArgs = args
      if (!socketScan.running) socketScan.running = true
      return
    }
    commandBatchFailed = false
    var next = commandQueue.slice()
    for (var i = 0; i < kittySockets.length; i++)
      next.push(["kitten", "@", "--to", "unix:" + kittySockets[i]].concat(args))
    commandQueue = next
    runNextCommand()
  }

  function runNextCommand() {
    if (kittyProcess.running || commandQueue.length === 0) return
    var next = commandQueue.slice()
    kittyProcess.command = next.shift()
    commandQueue = next
    kittyProcess.running = true
  }

  function applyAll() { enqueueForSockets(configArgs()) }

  function saveSettings() {
    statusText = "Saving…"
    saveDirProcess.running = true
  }

  function writeSettings() {
    var body = "# Managed by the Kitty Live Appearance plugin.\n"
      + "background_opacity " + opacityValue.toFixed(2) + "\n"
      + "dynamic_background_opacity yes\n"
      + "background_blur " + blurValue + "\n"
      + "font_size " + fontValue.toFixed(1) + "\n"
      + "window_padding_width " + paddingValue + "\n"
      + "window_margin_width " + marginValue + "\n"
      + "background " + String(backgroundColor) + "\n"
      + "font_family " + kittyFontFamily + "\n"
    liveConfigFile.setText(body)
    var main = mainConfigFile.text() || ""
    if (main.split("\n").indexOf("include kitty-live.conf") < 0)
      mainConfigFile.setText(main.replace(/\s*$/, "") + "\n\n# Live appearance overrides\ninclude kitty-live.conf\n")
    writeHyprSettings()
    applyAll()
    statusText = "Kitty and compositor settings saved"
  }

  function writeHyprSettings() {
    var active = compositorBypass ? "1.0" : compositorActiveOpacity.toFixed(2)
    var inactive = compositorBypass ? "1.0" : compositorInactiveOpacity.toFixed(2)
    var body = "-- Managed by Kitty Live Appearance.\n"
      + "hl.window_rule({\n"
      + "  name = \"kitty-live-config\",\n"
      + "  match = { class = \"^(kitty|org[.]omarchy[.]codex)$\" },\n"
      + "  opacity = \"" + active + " override " + inactive + " override\",\n"
      + "  blur = " + (compositorBlur ? "true" : "false") + ",\n"
      + "})\n"
    hyprLiveConfigFile.setText(body)
    var main = hyprMainConfigFile.text() || ""
    var includeLine = "require(\"hypr.kitty-live-config\")"
    if (main.indexOf(includeLine) < 0)
      hyprMainConfigFile.setText(main.replace(/\s*$/, "") + "\n\n-- Kitty Live Appearance compositor overrides\n" + includeLine + "\n")
  }

  function loadValues(text) {
    try {
      var data = JSON.parse(text)
      loading = true
      opacityValue = Number(data.opacity)
      blurValue = Number(data.blur)
      fontValue = Number(data.font)
      paddingValue = Number(data.padding)
      marginValue = Number(data.margin)
      kittyFontFamily = String(data.fontFamily)
      loadBackground(data.background)
      loading = false
      initialized = true
      statusText = kittySockets.length > 0 ? "Connected to " + kittySockets.length + " Kitty instance(s)" : "Ready"
    } catch (e) {
      loading = false
      initialized = true
      statusText = "Could not read Kitty settings"
    }
  }

  Timer {
    id: applyTimer
    interval: 55
    repeat: false
    onTriggered: root.startApply()
  }

  Timer {
    id: compositorApplyTimer
    interval: 55
    repeat: false
    onTriggered: root.applyCompositor()
  }

  Process {
    id: refreshProcess
    command: ["kitty", "+runpy", "import json; from kitty.config import load_config; o=load_config('" + root.mainConfigPath + "'); print(json.dumps({'opacity':o.background_opacity,'blur':o.background_blur,'font':o.font_size,'padding':o.window_padding_width.left,'margin':o.window_margin_width.left,'background':f'#{int(o.background):06x}','fontFamily':o.font_family.created_from_string}))"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.loadValues(text)
    }
  }

  Process {
    id: hyprClientScan
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var clients = JSON.parse(text)
          var addresses = []
          for (var i = 0; i < clients.length; i++)
            if (root.isKittyClient(clients[i])) addresses.push(clients[i].address)
          root.kittyWindowAddresses = addresses
          if (addresses.length > 0 && root.compositorApplyTimer.running === false) root.applyCompositor()
        } catch (e) {
          root.statusText = "Could not read Hyprland windows"
        }
      }
    }
  }

  Process {
    id: hyprProcess
    onExited: function(exitCode) {
      if (exitCode !== 0) root.statusText = "Hyprland control failed"
      if (root.hyprCommandQueue.length > 0) root.runNextHyprCommand()
      else if (exitCode === 0) root.statusText = "Compositor settings applied"
    }
  }

  Process {
    id: socketScan
    command: ["find", root.runtimeDir, "-maxdepth", "1", "-type", "s", "-name", "omarchy-kitty-*", "-print"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var cleaned = text.trim()
        root.kittySockets = cleaned === "" ? [] : cleaned.split("\n")
      }
    }
    onExited: function(exitCode) {
      if (root.deferredArgs) {
        var args = root.deferredArgs
        root.deferredArgs = null
        if (root.kittySockets.length > 0) root.enqueueForSockets(args)
        else root.statusText = "No running Kitty instance found"
      }
    }
  }

  Process {
    id: fontScan
    command: ["fc-list", ":spacing=100:charset=20-7e", "-f", "%{family[0]}\t%{style}\n"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var candidates = {}
        var options = []
        var lines = text.split("\n")
        for (var i = 0; i < lines.length; i++) {
          var fields = lines[i].split("\t")
          var family = (fields[0] || "").trim()
          var style = (fields[1] || "").toLowerCase()
          if (family === "") continue
          var key = family.toLowerCase()
          if (!candidates[key]) candidates[key] = { name: family, regular: false }
          if (style === "regular" || style.indexOf(",regular") >= 0 || style === "book" || style === "roman")
            candidates[key].regular = true
        }
        var rejected = /(emoji|symbol|icons?|signwriting|font awesome|material symbols|^omarchy$)/i
        for (var key in candidates) {
          var candidate = candidates[key]
          if (candidate.regular && !rejected.test(candidate.name))
            options.push({ value: candidate.name, label: candidate.name })
        }
        if (root.kittyFontFamily !== "" && !candidates[root.kittyFontFamily.toLowerCase()])
          options.push({ value: root.kittyFontFamily, label: root.kittyFontFamily })
        options.sort(function(a, b) { return a.label.localeCompare(b.label) })
        root.fontOptions = options
      }
    }
  }

  Process {
    id: kittyProcess
    onExited: function(exitCode) {
      if (exitCode !== 0) root.commandBatchFailed = true
      if (root.commandQueue.length > 0) root.runNextCommand()
      else {
        root.statusText = root.commandBatchFailed ? "Kitty control failed" : "Live settings applied"
        if (root.pendingApply) Qt.callLater(root.startApply)
      }
    }
  }

  Process {
    id: saveDirProcess
    command: ["mkdir", "-p", root.configDir]
    onExited: function(exitCode) {
      if (exitCode === 0) root.writeSettings()
      else root.statusText = "Save failed"
    }
  }

  FileView { id: mainConfigFile; path: root.mainConfigPath; atomicWrites: true; printErrors: false }
  FileView { id: liveConfigFile; path: root.liveConfigPath; atomicWrites: true; printErrors: false }
  FileView { id: hyprMainConfigFile; path: root.hyprMainConfigPath; atomicWrites: true; printErrors: false }
  FileView { id: hyprLiveConfigFile; path: root.hyprLiveConfigPath; atomicWrites: true; printErrors: false }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: false
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(content.implicitHeight)

    Column {
      id: content
      width: parent.width
      spacing: Style.space(14)

      Row {
        width: parent.width
        Text {
          text: "Kitty Live Appearance"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
        }
        Item { width: parent.width - parent.children[0].implicitWidth - refreshButton.width; height: 1 }
        Button {
          id: refreshButton
          width: Style.space(34); height: Style.space(34)
          iconText: "󰑐"; tooltipText: "Read current config"
          foreground: root.foreground
          onClicked: refreshProcess.running = true
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(7)

        Row {
          width: parent.width
          Text {
            text: "Background color"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }
          Item { width: parent.width - parent.children[0].implicitWidth - colorValue.width; height: 1 }
          Text {
            id: colorValue
            text: String(root.backgroundColor).toUpperCase()
            color: Color.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }
        }

        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(12)

          Item {
            id: colorField
            width: Style.space(320)
            height: Style.space(150)
            clip: true

            Rectangle {
              anchors.fill: parent
              color: Qt.hsva(root.hueValue, 1, 1, 1)
            }
            Rectangle {
              anchors.fill: parent
              gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "white" }
                GradientStop { position: 1; color: "transparent" }
              }
            }
            Rectangle {
              anchors.fill: parent
              gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: "black" }
              }
            }

            Rectangle {
              width: Style.space(14)
              height: width
              radius: width / 2
              x: Math.max(0, Math.min(parent.width - width, root.saturationValue * parent.width - width / 2))
              y: Math.max(0, Math.min(parent.height - height, (1 - root.brightnessValue) * parent.height - height / 2))
              color: "transparent"
              border.width: Math.max(2, Style.normalBorderWidth)
              border.color: root.brightnessValue > 0.55 ? "#202020" : "white"
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.CrossCursor
              function pick(mouse) {
                root.saturationValue = Math.max(0, Math.min(1, mouse.x / width))
                root.brightnessValue = Math.max(0, Math.min(1, 1 - mouse.y / height))
                root.setBackgroundFromHsv()
              }
              onPressed: function(mouse) { pick(mouse) }
              onPositionChanged: function(mouse) { if (pressed) pick(mouse) }
            }
          }

          Item {
            id: hueSlider
            width: Style.space(24)
            height: colorField.height

            Rectangle {
              anchors.fill: parent
              radius: width / 2
              gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.00; color: "#ff0000" }
                GradientStop { position: 0.17; color: "#ffff00" }
                GradientStop { position: 0.33; color: "#00ff00" }
                GradientStop { position: 0.50; color: "#00ffff" }
                GradientStop { position: 0.67; color: "#0000ff" }
                GradientStop { position: 0.83; color: "#ff00ff" }
                GradientStop { position: 1.00; color: "#ff0000" }
              }
            }

            Rectangle {
              width: parent.width + Style.space(6)
              height: Style.space(6)
              radius: height / 2
              x: -Style.space(3)
              y: Math.max(0, Math.min(parent.height - height, root.hueValue * parent.height - height / 2))
              color: Qt.hsva(root.hueValue, 1, 1, 1)
              border.width: Math.max(1, Style.normalBorderWidth)
              border.color: "white"
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              function pick(mouse) {
                root.hueValue = Math.max(0, Math.min(1, mouse.y / height))
                root.setBackgroundFromHsv()
              }
              onPressed: function(mouse) { pick(mouse) }
              onPositionChanged: function(mouse) { if (pressed) pick(mouse) }
            }
          }
        }
      }

      SearchableDropdown {
        width: parent.width
        label: "Font family"
        value: root.kittyFontFamily
        options: root.fontOptions
        placeholderText: root.fontOptions.length > 0 ? "Search installed fonts…" : "Loading fonts…"
        foreground: root.foreground
        fontFamily: root.fontFamily
        onChanged: function(v) {
          root.kittyFontFamily = v
          root.scheduleApply("fontFamily")
        }
      }

      Repeater {
        model: [
          { label: "Opacity", key: "opacity", min: 0.2, max: 1.0, step: 0.01, integer: false },
          { label: "Background blur", key: "blur", min: 0, max: 64, step: 1, integer: true },
          { label: "Font size", key: "font", min: 6, max: 28, step: 0.5, integer: false },
          { label: "Padding", key: "padding", min: 0, max: 40, step: 1, integer: true },
          { label: "Margin", key: "margin", min: 0, max: 40, step: 1, integer: true }
        ]

        Column {
          required property var modelData
          width: parent.width
          spacing: Style.space(5)

          Row {
            width: parent.width
            Text {
              text: modelData.label
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }
            Item { width: parent.width - parent.children[0].implicitWidth - valueText.width; height: 1 }
            Text {
              id: valueText
              text: modelData.key === "opacity" ? root.opacityValue.toFixed(2)
                    : modelData.key === "font" ? root.fontValue.toFixed(1) + " pt"
                    : (modelData.key === "blur" ? root.blurValue : modelData.key === "padding" ? root.paddingValue : root.marginValue) + " px"
              color: Color.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }
          }

          PanelSlider {
            width: parent.width
            bar: root.bar
            minimum: modelData.min
            maximum: modelData.max
            step: modelData.step
            integer: modelData.integer
            value: modelData.key === "opacity" ? root.opacityValue
                   : modelData.key === "blur" ? root.blurValue
                   : modelData.key === "font" ? root.fontValue
                   : modelData.key === "padding" ? root.paddingValue : root.marginValue
            onMoved: function(v) {
              if (modelData.key === "opacity") root.opacityValue = v
              else if (modelData.key === "blur") root.blurValue = Math.round(v)
              else if (modelData.key === "font") root.fontValue = Math.round(v * 2) / 2
              else if (modelData.key === "padding") root.paddingValue = Math.round(v)
              else root.marginValue = Math.round(v)
              root.scheduleApply(modelData.key)
            }
          }
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Color.muted
        opacity: 0.35
      }

      Row {
        width: parent.width
        Text {
          text: "Use compositor opacity"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }
        Item { width: parent.width - parent.children[0].implicitWidth - bypassSwitch.width; height: 1 }
        ToggleSwitch {
          id: bypassSwitch
          checked: !root.compositorBypass
          onToggled: {
            root.compositorBypass = !root.compositorBypass
            root.scheduleCompositorApply()
          }
        }
      }

      Text {
        width: parent.width
        text: root.compositorBypass ? "Off — Kitty owns transparency" : "On — Hyprland also changes window opacity"
        color: Color.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      Repeater {
        model: [
          { label: "Active window opacity", key: "active" },
          { label: "Inactive window opacity", key: "inactive" }
        ]
        Column {
          required property var modelData
          width: parent.width
          spacing: Style.space(5)
          opacity: root.compositorBypass ? 0.45 : 1.0
          Row {
            width: parent.width
            Text { text: modelData.label; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.body }
            Item { width: parent.width - parent.children[0].implicitWidth - compositorValue.width; height: 1 }
            Text {
              id: compositorValue
              text: (modelData.key === "active" ? root.compositorActiveOpacity : root.compositorInactiveOpacity).toFixed(2)
              color: Color.muted; font.family: root.fontFamily; font.pixelSize: Style.font.body
            }
          }
          PanelSlider {
            width: parent.width
            bar: root.bar
            enabled: !root.compositorBypass
            minimum: 0.2; maximum: 1.0; step: 0.01
            value: modelData.key === "active" ? root.compositorActiveOpacity : root.compositorInactiveOpacity
            onMoved: function(v) {
              if (modelData.key === "active") root.compositorActiveOpacity = v
              else root.compositorInactiveOpacity = v
              root.scheduleCompositorApply()
            }
          }
        }
      }

      Row {
        width: parent.width
        Text { text: "Compositor blur"; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.body }
        Item { width: parent.width - parent.children[0].implicitWidth - blurSwitch.width; height: 1 }
        ToggleSwitch {
          id: blurSwitch
          checked: root.compositorBlur
          onToggled: {
            root.compositorBlur = !root.compositorBlur
            root.scheduleCompositorApply()
          }
        }
      }

      Text {
        width: parent.width
        text: root.statusText
        color: Color.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      Row {
        anchors.right: parent.right
        spacing: Style.space(8)
        Button {
          text: "Reset"
          foreground: root.foreground
          onClicked: {
            root.opacityValue = 0.5; root.blurValue = 0; root.fontValue = 9
            root.paddingValue = 14; root.marginValue = 0
            root.compositorActiveOpacity = 1.0; root.compositorInactiveOpacity = 1.0
            root.compositorBypass = true; root.compositorBlur = true
            root.applyAll()
            root.applyCompositor()
          }
        }
        Button {
          text: "Save"
          foreground: root.foreground
          onClicked: {
            root.saveSettings()
          }
        }
      }
    }
  }
}

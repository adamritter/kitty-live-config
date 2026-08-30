# Kitty Live Appearance

A native Omarchy bar plugin for tuning Kitty's appearance while it is running.

## Features

- Live background color picker with saturation/value field and hue slider
- Background opacity and Wayland blur controls
- Searchable, terminal-safe font family picker and font size control
- Live window padding and margin controls
- Exact live Hyprland active/inactive window opacity using `override`, theme-opacity bypass, and compositor blur
- Persistent overrides stored separately in `~/.config/kitty/kitty-live.conf`
- Controls every running Omarchy-managed Kitty instance
- Recognizes Kitty-based Omarchy Codex windows with their custom `org.omarchy.codex` class

## Requirements

- Omarchy Quattro with the shell plugin system
- Kitty terminal emulator with remote control enabled
- Fontconfig (`fc-list`)

Your Kitty configuration must allow remote control and expose Omarchy sockets:

```conf
allow_remote_control yes
dynamic_background_opacity yes
listen_on unix:${XDG_RUNTIME_DIR}/omarchy-kitty-{kitty_pid}
```

## Install

```bash
omarchy plugin add https://github.com/adamritter/kitty-live-config.git --enable
```

Click the cat icon in the Omarchy bar. Changes are applied immediately. Select
**Save** to create `~/.config/kitty/kitty-live.conf` and include it from your
main Kitty configuration. Compositor settings are saved to
`~/.config/hypr/kitty-live-config.lua` and loaded from `hyprland.lua`.

## Remove

```bash
omarchy plugin remove io.github.adamritter.kitty-live-config
```

Removing the plugin does not delete `~/.config/kitty/kitty-live.conf` or its
include lines. Remove those and `~/.config/hypr/kitty-live-config.lua` manually
if you no longer want the saved overrides.

## External commands

The plugin invokes Kitty's official `kitten` remote-control client, `kitty
+runpy` to read the effective configuration, `fc-list` to discover suitable
monospace fonts, `find` to discover Omarchy-managed Kitty sockets, and
`hyprctl` to control the compositor. It does not use a shell script.

## License

MIT

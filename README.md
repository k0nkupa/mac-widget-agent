# Mac Widget Agent

Turn the output of a command into a small, movable macOS desktop widget. Each widget has a JSON file and its own refresh interval. Change the file while the app is running and the panel updates automatically.

The app uses SwiftUI and AppKit. It runs locally without a server, an AI subscription, or a developer account. Commands you choose can still contact external services.

## Build and open

You need an Apple silicon Mac running macOS 26 or later, with Xcode 26 or later and its command-line tools selected. From the repository root, run

```sh
./build.sh
open dist
```

Unzip **Mac Widget Agent.zip**, drag the app into Applications, and open it. The build uses a local ad hoc signature. The first launch creates a clock and a disk usage panel if the widgets folder does not exist yet.

Look for the four-square icon in the menu bar. Use it to open the widgets folder, refresh, hide, arrange, or quit. Drag a panel by its title. Normal windows sit above the panels.

## Resize a widget

Hover over a panel and drag its bottom-right arrow to change its width or height. The top-left corner stays in place.

Right-click and choose **Fit to Content** to adjust the height once for the current rows at the current width. Long results still scroll if they exceed the available space. **Reset Size** restores the dimensions in the widget definition.

The app remembers the size by widget ID across restarts without editing the JSON file.

## Choose which widgets appear

Open **Widgets** from the menu bar. Click a title to show or hide that widget. To keep just two, choose **Hide All**, then check the two you want. **Show All** selects every enabled widget.

The app remembers your selection by widget ID across restarts. Unchecked widgets stop refreshing, even during **Refresh All**. Your JSON files stay unchanged. Widgets with `"enabled": false` stay out of the menu.

Unchecking a widget clears its last result. If the widget is paused or set to **Manual Only**, choose **Refresh Now** after showing it again.

Use **Hide Widgets** to clear the desktop temporarily. **Show Widgets** brings back your selection. Refreshes continue during this temporary hide.

To organise the menu, choose **Widgets** > **Assign Group** and pick a widget, even one that's hidden. Select an existing group or type a new name and click **Save**. Clear the name to ungroup it. Groups only add menu headings. They leave visibility, refreshes and panel positions unchanged.

## Control refreshes

Right-click a live widget to change its schedule. The checkmark under **Refresh Interval** shows the current choice.

- Pick a preset or **Custom…** for a whole number of seconds, minutes, or hours between one second and 24 hours.
- Choose **Manual Only** to update only on **Refresh Now** or **Refresh All**.
- **Pause Refresh** keeps the current result visible and skips automatic refreshes and **Refresh All**. **Refresh Now** still works once. Changing the interval while paused keeps the widget paused until **Resume Refresh**.
- **Use Definition** follows the JSON interval again.

These choices are saved locally by widget ID. They survive restarts without changing the JSON file. Results stay in memory, so paused or manual widgets show **Refresh Now** after relaunch until you request data.

## Add a widget

**Only use commands you trust.** Widget definitions can run programs with your account's permissions. The app does not sandbox commands or enforce read-only behavior. Keep credentials and sensitive output out of definitions, screenshots, and Git.

Choose **Open Widgets Folder** and save this as `platform.json` using a plain-text editor.

```json
{
  "id": "platform",
  "title": "Processor architecture",
  "source": {
    "executable": "/usr/bin/uname",
    "arguments": ["-m"]
  },
  "format": "text",
  "field": "",
  "layout": "metric",
  "interval": 3600,
  "enabled": true
}
```

The new panel should show `arm64`. Edit the title and save to see live reload. Set `enabled` to `false` to stop refreshing and hide the panel. Remove the file to remove the widget.

You can also ask a local coding assistant to create the file. For example, “Show the last three commit subjects from this checkout in a list. Refresh every five minutes.” Review the command before enabling it.

## Reference

- [Developer guide](developer-guide.md) covers configuration, building, and verification.
- [Project context](context.md) explains the design and its limits.
- [Glossary](glossary.md) defines the terms used in configuration.
- [Agent instructions](AGENTS.md) describe safe local editing and contribution practices.

## Preview a draft before applying it

Keep the draft outside the Widgets folder. Right-click a running panel and choose **Preview with Draft…** for a temporary window or **Export Draft PNG…** for an image you can share in chat. Select a draft definition. Both actions reuse the last successful output from the panel you clicked. The data stays in memory unless you explicitly save the rendered image.

From a terminal, use the installed executable to preview a draft with built-in example values or a file of sample output.

```sh
widgets="/Applications/Mac Widget Agent.app/Contents/MacOS/Widgets"
"$widgets" preview draft.json --output preview.png
"$widgets" preview draft.json --data sample.json --desktop
```

Previewing never runs the draft command or changes live definitions. Close the preview with its red button. To apply a design, review the command and save the definition in the Widgets folder with the correct filename. See [appearance and formatting](developer-guide.md#appearance-and-formatting) for a complete example.

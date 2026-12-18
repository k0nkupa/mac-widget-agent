# Developer guide

## Local build

Run `./build.sh` from a checkout on an Apple silicon Mac with Xcode 26 or later. The script compiles the Swift files in Swift 6 mode, assembles a temporary app bundle, signs and verifies it locally, and writes `dist/Mac Widget Agent.zip`. No package download is required.

To inspect the result without launching it, run

```sh
work=$(mktemp -d)
ditto -x -k "dist/Mac Widget Agent.zip" "$work"
codesign --verify --strict --verbose "$work/Mac Widget Agent.app"
```

Quit any running copy before launching a new build. All builds under the same user read the same definitions. Use a separate macOS user for isolated testing if the current account has private widgets.

## Check widget visibility

With the sample widgets, move the clock and choose **Widgets** > **Hide All**. Select the clock again. Check its position and confirm that only the clock updates. Restart the app and verify the same selection. Try **Hide Widgets** and **Show Widgets** to restore just the clock. Choose **Widgets** > **Show All** to bring back both panels. Confirm that the JSON files did not change.

Assign a hidden widget to a new group. Verify it stays unchecked and the other panels keep their positions. Restart and check the group heading. Clear the group name and verify that the empty heading disappears.

## Check resizing

Drag the lower-right corner of a sample panel. Verify the top-left corner stays fixed and dragging the title still moves the panel. Hide and show the panel and restart the app to check persistence. Try **Fit to Content** on a summary with wrapped rows at two widths. Confirm that **Reset Size** clears the local `size.<id>` override and restores the definition size. Draft previews always use the draft dimensions.

## Configuration

Use **Open Widgets Folder** or go to `~/Library/Application Support/Mac Widget Agent/Widgets/`. Each definition must be a regular, non-symlink JSON file at most 64 KiB. Use the [README example](README.md#add-a-widget) as a starting point.

| Key | Values |
| --- | --- |
| `id` | 1–64 lowercase ASCII letters, digits, hyphens, or underscores. Save as `<id>.json`. |
| `title` | Display name. |
| `source.executable` | Absolute path to an installed program on local storage. |
| `source.arguments` | Array of strings. Use an empty array for no arguments. Each item is passed literally. |
| `source.directory` | Optional absolute working directory on local storage. |
| `format` | `text` for UTF-8 output or `json` for a JSON document. |
| `field` | String selecting values. See examples below. |
| `layout` | `metric`, `progress`, `status`, `list`, `summary`, `table`, or `text`. |
| `interval` | Default interval from 1 through 86400 whole seconds. Choose a frequency suitable for the command and any API limits. |
| `enabled` | Boolean. False hides the panel and stops new runs. |
| `symbol` | Optional SF Symbol name. |
| `width`, `height` | Optional integer dimensions in points. Width 220–900, height 130–800. Defaults are 265 by 133, 265 by 210 for a list, or 374 by 194 for summaries and tables. |

### Select and display values

- For text, `"1.4"` selects the fifth whitespace-separated item on the second nonempty line. Both indexes start at zero. The disk example uses this to read the percentage from `/bin/df -k /System/Volumes/Data`.
- For JSON, `"items.0.name"` reads the first item's name. Select a scalar or an array of scalars. For object rows in a list or status widget, configure formatting below. Null values cannot be rendered directly.
- For either format, `""` selects the whole result. List and text show up to 40 rows and 512 characters per row. Metric and status use the first value. Progress takes a number from 0 through 100 with an optional trailing percent sign and displays a rounded integer.

## Source map

| File | Responsibility |
| --- | --- |
| [App.swift](Sources/App.swift) | Menu, scheduling, panel placement, and shutdown. |
| [Model.swift](Sources/Model.swift) | Example definitions, file validation, and mapping. |
| [Runner.swift](Sources/Runner.swift) | Child processes, output bounds, and cancellation. |
| [Panel.swift](Sources/Panel.swift) | Refresh state and SwiftUI layouts. |

## Refresh scheduling

[Refresh.swift](Sources/Refresh.swift) defines the right-click menu and stores local choices in UserDefaults under `refresh.<id>`. A preset or custom choice overrides the file interval. **Use Definition** clears the override. Reusing an ID also reuses any saved preferences for it. Pause is independent of interval selection. Resuming an automatic widget requests fresh data on the next scheduler tick. Manual widgets wait for a request. Disabled definitions have no panel or scheduler activity.

To check a change, try a three-second custom interval on a disposable clock. Pause it and confirm **Refresh All** leaves it unchanged. Try **Refresh Now**, then resume. Select **Manual Only**, restart and verify the command waits for a request. Restore **Use Definition** and check that the file was unchanged.

## Verification and troubleshooting

1. Run `/usr/bin/uname -m` and compare it with the README widget. Edit the title and confirm the panel updates without restarting.
2. For a failure check, change only that sample's field to `"99"`. Expect a mapping warning. Restore the empty selector and check recovery.
3. Drag the sample panel, restart the app, and check the saved position. Remove only the sample you created.

If a panel disappears, check the menu for a filename or folder error. Confirm the ID, extension, file size, and permissions. A Finder launch does not load your shell profile. Test the exact executable and arguments without aliases, prompts, or shell expansion.

The runner discards stderr and limits stdout to 64 KiB. It checks a five-second budget while reading output. A blocked system launch can delay timeout reporting and quitting. Avoid network-mounted programs and working directories. Keep private command output out of bug reports.

## Appearance and formatting

Save the following as `draft.json` **outside** the live folder. The example uses a fixed sample from the system printf command so it can also run locally if you choose to install it.

```json
{
  "id": "runs",
  "title": "Deployment history",
  "symbol": "arrow.triangle.branch",
  "source": {
    "executable": "/usr/bin/printf",
    "arguments": ["%s", "[{\"state\":\"Succeeded\",\"started\":\"2026-01-02T14:30:00Z\"}]"]
  },
  "format": "json",
  "field": "",
  "layout": "list",
  "interval": 60,
  "enabled": true,
  "width": 350,
  "height": 175,
  "appearance": {
    "background": "glass",
    "scheme": "dark",
    "tint": "#74C7FF",
    "backgroundColor": "#152E5B",
    "opacity": 0.94,
    "cornerRadius": 24,
    "fontSize": 14
  },
  "formatting": {
    "statusField": "state",
    "dateField": "started",
    "dateFormat": "dd MMM, h:mm a",
    "timeZone": "UTC",
    "statusColors": {"Succeeded": "mint", "Failed": "red", "In progress": "orange"}
  }
}
```

Both sections are optional. Existing definitions keep their original data mapping. Appearance options apply independently to each widget.

| Appearance key | Meaning |
| --- | --- |
| `background` | `glass`, `solid`, or `transparent`. Omit for a neutral surface that is slightly translucent in dark mode. Reduce Transparency uses an opaque fallback. |
| `scheme` | `dark`, `light`, or `system` (default). |
| `tint`, `backgroundColor`, `textColor` | Accent, surface, and foreground. Use `#RRGGBB` or red, green, orange, yellow, mint, cyan, blue, purple, pink, white, black, gray. |
| `opacity` | Surface opacity from 0 to 1. Text stays legible independently. |
| `cornerRadius`, `fontSize` | Radius from 0 to 80 points and content font size from 9 to 72 points. Increase panel size for larger type. |

For `summary` and `table`, select a JSON array of objects. Each needs nonempty strings for `label` and `value`. A summary uses the first value as its headline and shows the first label beside it. Scroll the rows below for more detail. A table aligns every value on the right. Both layouts support an optional Boolean `alert`, SF Symbol name `symbol`, and ISO 8601 `startTime`. Use `formatting.dateFormat` and `formatting.timeZone` to display dates.

```json
[
  {"label": "to review", "value": "2"},
  {"label": "Open", "value": "6"},
  {"label": "Failed checks", "value": "1", "alert": true}
]
```

For a list or status widget, set `formatting` to read objects after applying the usual `field` selector. Each row may include a label, a status and an ISO 8601 timestamp with a zone. Default keys are `label`, `status` and `startTime`. Override them with `labelField`, `statusField` and `dateField`. Explicitly selected keys must exist. Use exact status strings in `statusColors` to color the dots. Scalar rows can also match colors by their full text.

For prejoined strings like `Succeeded · 2026-01-02T14:30:00Z`, set `"separator": "·"` instead of field names. The final separator splits the status from the timestamp. This works with text lines and JSON string arrays.

Use a DateFormatter pattern for `dateFormat` (default `dd MMM, h:mm a`) and a time zone identifier for `timeZone` (default local). Choose `"dateFormat": "relative"` for elapsed time. Relative labels update every minute in live panels. Preview data is static.

### Check a preview

Use the CLI examples in the README. Without `--data`, built-in sample values demonstrate the layout without testing field selectors. For a mapping check, save the following as `sample.json` and pass `--data sample.json` with either mode.

```json
[
  {"state":"Succeeded","started":"2026-01-02T14:30:00Z"},
  {"state":"Failed","started":"2026-01-02T13:15:00Z"}
]
```

Expect mint and red dots beside the two rows with UTC times of 2:30 PM and 1:15 PM. The CLI requires a fresh PNG filename. Input files must be regular files up to 64 KiB. No commands or refresh timers run in the preview process. A PNG shows the widget alone. Glass can look different against a real wallpaper. Inspect images for private information before sharing.

# Developer guide

## Local build

Run `./build.sh` from a checkout on an Apple silicon Mac with Xcode 26 or later. The script compiles the four Swift files in Swift 6 mode, assembles a temporary app bundle, signs and verifies it locally, and writes `dist/Mac Widget Agent.zip`. No package download is required.

To inspect the result without launching it, run

```sh
work=$(mktemp -d)
ditto -x -k "dist/Mac Widget Agent.zip" "$work"
codesign --verify --strict --verbose "$work/Mac Widget Agent.app"
```

Quit any running copy before launching a new build. All builds under the same user read the same definitions. Use a separate macOS user for isolated testing if the current account has private widgets.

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
| `layout` | `metric`, `progress`, `status`, `list`, or `text`. |
| `interval` | Integer from 1 through 86400 seconds. Choose a frequency suitable for the command and any API limits. |
| `enabled` | Boolean. False hides the panel and stops new runs. |
| `symbol` | Optional SF Symbol name. |
| `width`, `height` | Optional integer dimensions in points. Width 220–900, height 130–800. Defaults are 265 by 133, or 265 by 210 for a list. |

### Select and display values

- For text, `"1.4"` selects the fifth whitespace-separated item on the second nonempty line. Both indexes start at zero. The disk example uses this to read the percentage from `/bin/df -k /System/Volumes/Data`.
- For JSON, `"items.0.name"` reads the first item's name. Select a scalar or an array of scalars. Objects and null values cannot be rendered directly.
- For either format, `""` selects the whole result. List and text show up to 40 rows and 512 characters per row. Metric and status use the first value. Progress takes a number from 0 through 100 with an optional trailing percent sign and displays a rounded integer.

## Source map

| File | Responsibility |
| --- | --- |
| [App.swift](Sources/App.swift) | Menu, scheduling, panel placement, and shutdown. |
| [Model.swift](Sources/Model.swift) | Example definitions, file validation, and mapping. |
| [Runner.swift](Sources/Runner.swift) | Child processes, output bounds, and cancellation. |
| [Panel.swift](Sources/Panel.swift) | Refresh state and SwiftUI layouts. |

## Verification and troubleshooting

1. Run `/usr/bin/uname -m` and compare it with the README widget. Edit the title and confirm the panel updates without restarting.
2. For a failure check, change only that sample's field to `"99"`. Expect a mapping warning. Restore the empty selector and check recovery.
3. Drag the sample panel, restart the app, and check the saved position. Remove only the sample you created.

If a panel disappears, check the menu for a filename or folder error. Confirm the ID, extension, file size, and permissions. A Finder launch does not load your shell profile. Test the exact executable and arguments without aliases, prompts, or shell expansion.

The runner discards stderr and limits stdout to 64 KiB. It checks a five-second budget while reading output. A blocked system launch can delay timeout reporting and quitting. Avoid network-mounted programs and working directories. Keep private command output out of bug reports.

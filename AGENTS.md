# Working on Mac Widget Agent

Read [README.md](README.md) and [developer-guide.md](developer-guide.md) first. Keep this repository safe for public use.

## Local widget requests

- For a widget request, change one definition in the user's local Widgets folder. No Swift change or rebuild is needed.
- Check existing filenames and inspect only relevant definitions. Preserve unrelated files, layout choices, and stable IDs.
- Use an installed, noninteractive read-only executable with explicit arguments. Verify its path and inspect a bounded sample before scheduling repeated use. Confirm authority for external services. Avoid shell evaluation, writes, and secrets.
- Save atomically with a temporary file in the same folder and rename it to the matching JSON filename. Confirm the rendered output and one refresh when possible. Report the file and any verification gaps.

## Source changes

- Keep the renderer and runner independent of individual providers. Use built-in macOS commands and synthetic data for examples.
- Preserve existing local changes. Build with `./build.sh` and exercise the affected behavior using the developer guide.
- Never commit real definitions, account identifiers, machine paths, logs, screenshots of private data, credentials, or build artifacts. Inspect the staged diff and commit identity before publishing.

## Preview requests

Keep drafts and data outside the live folder and repository. Run the installed Widgets executable with `preview` and a new PNG path for chat or `--desktop` for a temporary window. Use synthetic examples by default. Label sample results clearly. Never run a draft command just to preview it. The live panel's preview and export actions can reuse its last successful output. Do not apply a draft until requested.

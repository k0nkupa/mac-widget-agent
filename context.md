# Project context

Mac Widget Agent is for information you already know how to read from a command line and want to glance at throughout the day. A widget combines a command, a selection from its output, a layout, and a refresh interval.

## How a refresh works

1. The menu bar app checks the local Widgets folder about once a second. It creates, replaces, or removes desktop panels as definitions change.
2. When a widget is due, the app runs the specified executable directly. One run per widget ID can be active at a time.
3. The mapper selects text or JSON values from standard output. The panel displays them using one of five layouts.
4. If a command or mapping fails, the panel can show its last successful result with a stale warning. Results live in memory. The JSON files and saved window positions survive a restart.

AppKit panels allow free placement and app-controlled timing. They do not appear in the system WidgetKit gallery. SwiftUI renders the content. The app has no remote control service, built-in provider accounts, or cloud database. An editor or local assistant can manage the same files.

## Trust boundary

A widget is a recurring instruction to run a program. Anyone who can change its definition can change what runs. Use trusted local files and commands with only the permissions they need. A timeout limits a run but cannot undo its effects.

The app hides panels if it cannot read their definitions. It checks the folder again automatically. This stops new runs from old definitions while access is unavailable. See the [developer guide](developer-guide.md) for troubleshooting.

## Drafts

The preview command branches before the desktop scheduler starts. It creates a read-only view of sample values or supplied data. The running app can also map a draft over an in-memory snapshot of one panel's last successful output. Both paths share the live card renderer. A preview never registers a frame autosave name or installs the draft.

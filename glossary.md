# Glossary

| Term | Meaning |
| --- | --- |
| Widget | One recurring command and the way its output is displayed. |
| Definition | A local JSON file describing a widget. Its filename matches its ID. |
| Panel | The movable desktop window that displays a widget. |
| Source | The executable, argument list, and optional working directory. |
| Standard output (stdout) | The command's normal output, which the app reads. Error output is discarded. |
| Field | A selector for a line and column of text or a path through JSON. An empty string selects the entire output. |
| Scalar | A single string, number, or Boolean value. |
| Layout | One of the five ways to show selected values. |
| Refresh interval | The requested time in seconds between runs. Sleep or a command still running can delay a refresh. |
| Stale | The displayed result came from an earlier successful run. The latest refresh failed. |
| Ad hoc signature | A local code signature created without a developer certificate. It does not provide notarization. |
| Draft | A widget definition stored outside the live folder for preview. |
| Snapshot | One command result used to render a draft without running the command again. |

import SwiftUI
import AppKit

@MainActor
enum Preview {
    static func run(_ args: [String]) {
        NSApp.setActivationPolicy(.accessory)
        do {
            guard let draft = args.first, !draft.hasPrefix("--") else { throw Issue.missing }
            var input: URL?
            var output: URL?
            var desktop = false
            var options = args.dropFirst().makeIterator()
            while let option = options.next() {
                if option == "--desktop", !desktop { desktop = true; continue }
                guard let value = options.next(), !value.hasPrefix("--") else { throw Issue.missing }
                switch option {
                case "--data" where input == nil: input = URL(filePath: value)
                case "--output" where output == nil: output = URL(filePath: value)
                default: throw Issue.missing
                }
            }
            guard desktop != (output != nil) else { throw Issue.missing }
            let widget = try Definitions.readWidget(URL(filePath: draft))
            let monitor = Monitor(widget)
            if let input {
                monitor.rows = try widget.map(Definitions.readFile(input))
            } else {
                monitor.rows = samples(widget)
            }
            monitor.updated = .now
            if let output {
                guard output.pathExtension.lowercased() == "png" else { throw Issue.missing }
                try png(monitor).write(to: output, options: .withoutOverwriting)
            } else {
                let delegate = PreviewDelegate()
                NSApp.delegate = delegate
                show(monitor)
                withExtendedLifetime(delegate) { NSApp.run() }
            }
        } catch {
            let message = """
            Preview failed. Check the draft, sample data and unused PNG path.
            Widgets preview draft.json [--data sample.txt] (--output new.png | --desktop)

            """
            FileHandle.standardError.write(Data(message.utf8))
            exit(1)
        }
    }

    static func chooseDraft(_ data: Data, updated: Date?, export: Bool = false) {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.json]
        picker.prompt = "Preview"
        guard picker.runModal() == .OK, let file = picker.url else { return }
        do {
            let widget = try Definitions.readWidget(file)
            let monitor = Monitor(widget)
            monitor.rows = try widget.map(data)
            monitor.updated = updated
            if export {
                let save = NSSavePanel()
                save.allowedContentTypes = [.png]
                save.nameFieldStringValue = widget.id + "-preview.png"
                guard save.runModal() == .OK, let url = save.url else { return }
                try png(monitor).write(to: url, options: .atomic)
            } else {
                show(monitor)
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = export ? "Cannot export draft" : "Cannot preview draft"
            alert.informativeText = "Check the file permissions and the mapping against the last successful output."
            alert.runModal()
        }
    }

    private static func samples(_ widget: Widget) -> [Row] {
        switch widget.layout {
        case .progress: return [Row(text: "72")]
        case .metric: return [Row(text: "1,284")]
        case .text: return [Row(text: "Sample output"), Row(text: "All systems ready")]
        case .summary:
            return [Row(text: "to review", value: "2"), Row(text: "Open", value: "6"),
                    Row(text: "Failed checks", value: "1", alert: true), Row(text: "Approved", value: "3")]
        case .table:
            return [Row(text: "Passed", date: .now, value: "12m 04s", symbol: "checkmark.circle"),
                    Row(text: "Failed", date: Date.now.addingTimeInterval(-3600), value: "3m 15s",
                        alert: true, symbol: "xmark.circle.fill")]
        case .status, .list:
            let defaults = ["Succeeded", "InProgress", "Failed"]
            let statuses = widget.formatting?.statusColors?.keys.sorted() ?? []
            return (widget.layout == .list ? Array(0..<4) : [0]).map { i in
                let status = statuses.isEmpty ? defaults[i % defaults.count] : statuses[i % statuses.count]
                return Row(text: status, status: status,
                           date: widget.formatting == nil ? nil : Date.now.addingTimeInterval(-Double(300 + i * 3600)))
            }
        }
    }

    private static func show(_ monitor: Monitor) {
        let panel = PreviewWindow(contentRect: NSRect(origin: .zero, size: monitor.widget.size),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Preview · " + monitor.widget.title
        panel.isReleasedWhenClosed = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.contentView = NSHostingView(rootView: Card(monitor: monitor, refresh: nil))
        panel.setContentSize(monitor.widget.size)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func png(_ monitor: Monitor) throws -> Data {
        let size = monitor.widget.size
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        let view = NSHostingView(rootView: Card(monitor: monitor, refresh: nil))
        window.contentView = view
        window.setContentSize(size)
        view.layoutSubtreeIfNeeded()
        let bounds = NSRect(origin: .zero, size: size)
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: bounds) else { throw Issue.failed }
        view.cacheDisplay(in: bounds, to: bitmap)
        guard let bytes = bitmap.representation(using: .png, properties: [:]) else { throw Issue.failed }
        return bytes
    }
}

private final class PreviewWindow: NSPanel {
    override func cancelOperation(_ sender: Any?) { close() }
}

private final class PreviewDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

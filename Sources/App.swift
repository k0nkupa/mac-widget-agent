import SwiftUI
import AppKit

@MainActor
final class Desktop: NSObject, NSApplicationDelegate {
    private struct WidgetMenuEntry: Equatable {
        let id: String
        let title: String
    }

    private static let hiddenWidgetsKey = "hiddenWidgetIDs"
    private var status: NSStatusItem!
    private var panels: [String: (DesktopPanel, Monitor)] = [:]
    private var timer: Timer?
    private var menuError = NSMenuItem()
    private let widgetsMenu = NSMenu()
    private let visibilityItem = NSMenuItem(title: "Hide Widgets", action: #selector(toggleVisibility), keyEquivalent: "")
    private var widgetMenuEntries: [WidgetMenuEntry]?
    private var groups = UserDefaults.standard.dictionary(forKey: "widgetGroups") as? [String: String] ?? [:]
    private var hiddenWidgets = Set(UserDefaults.standard.stringArray(forKey: Desktop.hiddenWidgetsKey) ?? [])
    private var visible = true
    private let started = ContinuousClock.now
    private var scanning = false
    private var quitting = false
    private var pending: Set<String> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "rectangle.grid.2x2", accessibilityDescription: "Mac Widget Agent")
        let menu = NSMenu()
        menu.addItem(menuError)
        menuError.isHidden = true
        menu.addItem(withTitle: "Open Widgets Folder", action: #selector(openFolder), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Refresh All", action: #selector(refreshAll), keyEquivalent: "").target = self
        let widgetsItem = NSMenuItem(title: "Widgets", action: nil, keyEquivalent: "")
        widgetsItem.submenu = widgetsMenu
        menu.addItem(widgetsItem)
        updateWidgetMenu([])
        visibilityItem.target = self
        menu.addItem(visibilityItem)
        menu.addItem(withTitle: "Arrange Widgets", action: #selector(arrange), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Mac Widget Agent", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        do { try Config.prepare() } catch { showError("Cannot prepare Widgets folder") }
        reload()
        let clock = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                self.reload()
            }
        }
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
    }

    private func showError(_ message: String) {
        menuError.title = message
        menuError.isHidden = message.isEmpty
        status.button?.appearsDisabled = !message.isEmpty
        status.button?.toolTip = message.isEmpty ? "Mac Widget Agent" : message
    }

    private func reload() {
        guard !scanning, !quitting else { return }
        scanning = true
        Task {
            let definitions = await Task.detached(priority: .utility) { Definitions.load() }.value
            scanning = false
            guard !quitting else { return }
            let elapsed = started.duration(to: .now).components
            let tick = Int(elapsed.seconds) + (elapsed.attoseconds >= 500_000_000_000_000_000 ? 1 : 0)
            updateWidgetMenu(definitions.widgets)
            let widgets = definitions.widgets.filter { !hiddenWidgets.contains($0.id) }
            let active = Set(widgets.map(\.id))
            for id in Set(panels.keys).subtracting(active) { _ = remove(id) }
            for w in widgets {
                if panels[w.id]?.1.widget != w {
                    let monitor: Monitor
                    if let current = panels[w.id]?.1, current.updatePresentation(w) {
                        monitor = current
                    } else {
                        monitor = Monitor(w, schedule: .load(w.id))
                    }
                    let origin = remove(w.id, keeping: monitor)
                    create(monitor, origin: origin)
                }
                if let monitor = panels[w.id]?.1, monitor.due(at: tick) {
                    refresh(monitor, tick: tick)
                }
            }
            showError(definitions.error)
        }
    }

    private func updateWidgetMenu(_ widgets: [Widget]) {
        let entries = widgets.map { WidgetMenuEntry(id: $0.id, title: $0.title) }
        guard widgetMenuEntries != entries else { return }
        widgetMenuEntries = entries
        rebuildWidgetMenu(entries)
    }

    private func rebuildWidgetMenu(_ entries: [WidgetMenuEntry]) {
        widgetsMenu.removeAllItems()
        if entries.isEmpty {
            widgetsMenu.addItem(withTitle: "No Enabled Widgets", action: nil, keyEquivalent: "")
            return
        }
        widgetsMenu.addItem(withTitle: "Show All", action: #selector(showAllWidgets), keyEquivalent: "").target = self
        widgetsMenu.addItem(withTitle: "Hide All", action: #selector(hideAllWidgets), keyEquivalent: "").target = self
        let assignments = NSMenu()
        widgetsMenu.addItem(withTitle: "Assign Group", action: nil, keyEquivalent: "").submenu = assignments
        widgetsMenu.addItem(.separator())
        let titles = Dictionary(grouping: entries, by: \.title)
        let sorted = entries.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        let sections = Dictionary(grouping: sorted) { groups[$0.id] ?? "" }
        for name in sections.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            if sections.count > 1 || !name.isEmpty {
                widgetsMenu.addItem(.sectionHeader(title: name.isEmpty ? "Ungrouped" : name))
            }
            for entry in sections[name] ?? [] {
                let title = (titles[entry.title]?.count ?? 0) > 1 ? "\(entry.title) (\(entry.id))" : entry.title
                let assignment = assignments.addItem(withTitle: title, action: #selector(assignGroup(_:)), keyEquivalent: "")
                assignment.representedObject = entry.id
                assignment.target = self
                let item = widgetsMenu.addItem(withTitle: title, action: #selector(toggleWidget(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = entry.id
                item.state = hiddenWidgets.contains(entry.id) ? .off : .on
            }
        }
    }

    @objc private func assignGroup(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        let alert = NSAlert()
        alert.messageText = sender.title
        alert.informativeText = "Choose or type a group name. Leave it blank to ungroup this widget."
        let names = NSComboBox(frame: NSRect(x: 0, y: 0, width: 280, height: 26))
        names.addItems(withObjectValues: Set(groups.values).sorted())
        names.placeholderString = "Ungrouped"
        names.stringValue = groups[id] ?? ""
        alert.accessoryView = names
        alert.window.initialFirstResponder = names
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = names.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        groups[id] = name.isEmpty || name.localizedCaseInsensitiveCompare("Ungrouped") == .orderedSame ? nil : name
        UserDefaults.standard.set(groups, forKey: "widgetGroups")
        rebuildWidgetMenu(widgetMenuEntries ?? [])
    }

    private func setWidgetVisibility(_ show: Bool, for ids: [String]) {
        let updated = show ? hiddenWidgets.subtracting(ids) : hiddenWidgets.union(ids)
        if updated != hiddenWidgets {
            hiddenWidgets = updated
            UserDefaults.standard.set(hiddenWidgets.sorted(), forKey: Self.hiddenWidgetsKey)
            for item in widgetsMenu.items {
                if let id = item.representedObject as? String {
                    item.state = hiddenWidgets.contains(id) ? .off : .on
                }
            }
            if !show {
                for id in ids { _ = remove(id) }
            }
            reload()
        }
        if show { setVisible(true) }
    }

    private func remove(_ id: String, keeping retained: Monitor? = nil) -> NSPoint? {
        guard let (panel, monitor) = panels.removeValue(forKey: id) else { return nil }
        if monitor !== retained { monitor.retire() }
        panel.setFrameAutosaveName("")
        panel.orderOut(nil)
        return NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
    }

    private func refresh(_ monitor: Monitor, tick: Int) {
        let id = monitor.widget.id
        guard pending.insert(id).inserted else { return }
        let runner = monitor.begin(at: tick)
        Task {
            await monitor.refresh(using: runner)
            pending.remove(id)
            if quitting && pending.isEmpty { NSApp.reply(toApplicationShouldTerminate: true) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitting = true
        timer?.invalidate()
        guard !pending.isEmpty else { return .terminateNow }
        for (_, monitor) in panels.values { monitor.runner.cancel() }
        return .terminateLater
    }

    private func position(_ window: NSPanel, avoiding occupied: [NSRect]) {
        guard let frame = NSScreen.main?.visibleFrame.insetBy(dx: 18, dy: 18) else { return }
        let size = window.frame.size
        var right = frame.maxX
        var top = frame.maxY
        while right - size.width >= frame.minX {
            let candidate = NSRect(x: right - size.width, y: top - size.height, width: size.width, height: size.height)
            if candidate.minY < frame.minY {
                let column = occupied.filter { $0.maxX > candidate.minX && $0.minX < right }
                guard let left = column.map(\.minX).min() else { break }
                right = left - 14
                top = frame.maxY
            } else if let hit = occupied.first(where: { $0.insetBy(dx: -13, dy: -13).intersects(candidate) }) {
                top = hit.minY - 14
            } else {
                window.setFrameOrigin(candidate.origin)
                return
            }
        }
        let steps = max(1, Int((frame.height - 44) / 44))
        let offset = CGFloat(occupied.count % steps)
        let left = max(frame.minX, frame.maxX - size.width - offset * 24)
        window.setFrameTopLeftPoint(NSPoint(x: left, y: frame.maxY - offset * 44))
    }

    private func savedAnchor(_ key: String) -> NSPoint? {
        // AppKit can remap a secondary display's saved frame onto the main display.
        guard let frame = UserDefaults.standard.string(forKey: "NSWindow Frame " + key) else { return nil }
        let parts = frame.split(separator: " ")
        guard parts.count == 8, let x = Double(parts[0]), let y = Double(parts[1]),
              let height = Double(parts[3]), x.isFinite, (y + height).isFinite else { return nil }
        return NSPoint(x: x, y: y + height)
    }

    private func create(_ monitor: Monitor, origin: NSPoint?) {
        let w = monitor.widget
        let panel = DesktopPanel(widget: w)
        let size = panel.frame.size
        panel.title = w.title
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: Card(monitor: monitor, resize: { [weak panel] action in
            switch action {
            case .fit: panel?.fit(monitor)
            case .reset: panel?.resetSize()
            }
        }, refresh: { [weak self] in
            monitor.requested = true
            self?.reload()
        }))
        host.sizingOptions = []
        panel.contentView = host
        position(panel, avoiding: panels.values.map { $0.0.frame })
        let key = "Widget-" + w.id
        let preferred = origin ?? savedAnchor(key)
        if !panel.setFrameAutosaveName(key) { _ = panel.setFrameUsingName(key) }
        let anchor = preferred ?? NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        panel.setContentSize(size)
        panel.setFrameTopLeftPoint(anchor)
        let heading = NSRect(x: panel.frame.minX, y: panel.frame.maxY - 40, width: size.width, height: 40)
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersection(heading).width > 100 && $0.visibleFrame.intersection(heading).height >= 30 }) {
            position(panel, avoiding: panels.values.map { $0.0.frame })
        }
        panel.saveFrame(usingName: key)
        panels[w.id] = (panel, monitor)
        if visible { panel.orderFrontRegardless() }
    }

    @objc private func openFolder() { NSWorkspace.shared.open(Config.folder) }
    @objc private func refreshAll() {
        for (_, monitor) in panels.values where !monitor.schedule.paused { monitor.bulkRequested = true }
        reload()
    }
    private func setVisible(_ show: Bool) {
        guard visible != show else { return }
        visible = show
        visibilityItem.title = visible ? "Hide Widgets" : "Show Widgets"
        for (panel, _) in panels.values { if visible { panel.orderFrontRegardless() } else { panel.orderOut(nil) } }
    }
    @objc private func toggleVisibility() { setVisible(!visible) }
    @objc private func toggleWidget(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        setWidgetVisibility(hiddenWidgets.contains(id), for: [id])
    }
    @objc private func showAllWidgets() {
        setWidgetVisibility(true, for: (widgetMenuEntries ?? []).map(\.id))
    }
    @objc private func hideAllWidgets() {
        setWidgetVisibility(false, for: (widgetMenuEntries ?? []).map(\.id))
    }
    @objc private func arrange() {
        var occupied: [NSRect] = []
        for key in panels.keys.sorted() {
            if let panel = panels[key]?.0 {
                position(panel, avoiding: occupied)
                occupied.append(panel.frame)
            }
        }
    }
}

@main
enum App {
    @MainActor static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.dropFirst().first == "preview" {
            Preview.run(Array(CommandLine.arguments.dropFirst(2)))
            return
        }
        let desktop = Desktop()
        app.delegate = desktop
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(desktop) { app.run() }
    }
}

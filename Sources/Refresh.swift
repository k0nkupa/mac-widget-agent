import SwiftUI
import AppKit

struct RefreshSchedule: Codable, Equatable {
    var seconds: Int?
    var manual = false
    var paused = false

    var automatic: Bool { !manual && !paused }

    static func load(_ id: String) -> Self {
        guard let data = UserDefaults.standard.data(forKey: "refresh." + id),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              (1...86400).contains(value.seconds ?? 1) else { return Self() }
        return value
    }

    func save(_ id: String) {
        let key = "refresh." + id
        if self == Self() { UserDefaults.standard.removeObject(forKey: key) }
        else { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: key) }
    }

    static func label(_ seconds: Int) -> String {
        let (value, unit) = seconds.isMultiple(of: 3600) ? (seconds / 3600, "hour")
            : seconds.isMultiple(of: 60) ? (seconds / 60, "minute") : (seconds, "second")
        return "\(value) \(unit)" + (value == 1 ? "" : "s")
    }
}

struct RefreshControls: View {
    let monitor: Monitor
    private let presets = [10, 30, 60, 300, 900, 1800, 3600]
    private var schedule: RefreshSchedule { monitor.schedule }

    var body: some View {
        Menu("Refresh Interval") {
            choice("Use Definition (\(RefreshSchedule.label(monitor.widget.interval)))",
                   selected: !schedule.manual && schedule.seconds == nil) { monitor.setInterval(nil) }
            Divider()
            ForEach(presets, id: \.self) { seconds in
                choice(RefreshSchedule.label(seconds), selected: !schedule.manual && schedule.seconds == seconds) {
                    monitor.setInterval(seconds)
                }
            }
            let custom = !schedule.manual && schedule.seconds != nil && !presets.contains(monitor.interval)
            choice(custom ? "Custom (\(RefreshSchedule.label(monitor.interval)))…" : "Custom…", selected: custom) {
                Task { @MainActor in customInterval() }
            }
            Divider()
            choice("Manual Only", selected: schedule.manual) { monitor.useManual() }
        }
        Button(schedule.paused ? "Resume Refresh" : "Pause Refresh") { monitor.togglePause() }
    }

    private func choice(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Toggle(label, isOn: Binding(get: { selected }, set: { _ in action() }))
    }

    private func customInterval() {
        let alert = NSAlert()
        alert.messageText = "Refresh Interval"
        alert.informativeText = "Choose a whole number from 1 second to 24 hours."
        let factors = [1, 60, 3600]
        let index = factors.lastIndex { monitor.interval.isMultiple(of: $0) } ?? 0
        let amount = NSTextField(string: String(monitor.interval / factors[index]))
        let unit = NSPopUpButton()
        unit.addItems(withTitles: ["Seconds", "Minutes", "Hours"])
        unit.selectItem(at: index)
        let stack = NSStackView(views: [amount, unit])
        stack.orientation = .horizontal
        stack.frame = NSRect(x: 0, y: 0, width: 265, height: 32)
        amount.setContentHuggingPriority(.defaultLow, for: .horizontal)
        alert.accessoryView = stack
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = amount
        NSApp.activate(ignoringOtherApps: true)
        while alert.runModal() == .alertFirstButtonReturn {
            let factor = factors[unit.indexOfSelectedItem]
            if let value = Int(amount.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)),
               (1...(86400 / factor)).contains(value) {
                monitor.setInterval(value * factor)
                return
            }
            alert.informativeText = "Invalid interval. Enter 1–86400 seconds, 1–1440 minutes, or 1–24 hours."
            amount.selectText(nil)
        }
    }
}

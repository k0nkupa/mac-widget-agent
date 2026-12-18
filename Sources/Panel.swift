import SwiftUI
import AppKit

@MainActor @Observable
final class Monitor {
    private(set) var widget: Widget
    private(set) var runner = Runner()
    private(set) var schedule = RefreshSchedule()
    var requested = false
    var bulkRequested = false
    private var retired = false
    var interval: Int { schedule.seconds ?? widget.interval }
    var rows: [Row] = []
    var lastOutput: Data?
    var issue: Issue?
    var updated: Date?
    var busy = false
    private var lastTick: Int?
    private enum Trigger { case automatic, all, individual }
    private var trigger = Trigger.automatic

    func due(at tick: Int) -> Bool {
        requested || (!schedule.paused && bulkRequested) || (schedule.automatic && tick >= (lastTick.map { $0 + interval } ?? 0))
    }

    func begin(at tick: Int) -> Runner {
        trigger = requested ? .individual : (bulkRequested ? .all : .automatic)
        requested = false
        bulkRequested = false
        lastTick = tick
        return runner
    }

    init(_ widget: Widget, schedule: RefreshSchedule = RefreshSchedule()) {
        self.widget = widget
        self.schedule = schedule
    }

    func updatePresentation(_ replacement: Widget) -> Bool {
        guard widget.id == replacement.id, widget.source == replacement.source,
              widget.format == replacement.format, widget.field == replacement.field,
              widget.layout == replacement.layout,
              widget.formatting?.labelField == replacement.formatting?.labelField,
              widget.formatting?.statusField == replacement.formatting?.statusField,
              widget.formatting?.dateField == replacement.formatting?.dateField,
              widget.formatting?.separator == replacement.formatting?.separator
        else { return false }
        if widget.format == .json, widget.layout == .list || widget.layout == .status,
           (widget.formatting == nil) != (replacement.formatting == nil) {
            guard !busy, issue != .mapping, let data = lastOutput,
                  let remapped = try? replacement.map(data) else { return false }
            rows = remapped
        }
        widget = replacement
        return true
    }

    func retire() {
        retired = true
        runner.cancel()
    }

    func setInterval(_ seconds: Int?) {
        apply(RefreshSchedule(seconds: seconds, paused: schedule.paused))
    }

    func useManual() {
        apply(RefreshSchedule(seconds: schedule.seconds, manual: true, paused: schedule.paused))
    }

    func togglePause() {
        var value = schedule
        value.paused.toggle()
        apply(value)
    }

    private func apply(_ value: RefreshSchedule) {
        guard !retired, schedule != value else { return }
        let previous = schedule
        schedule = value
        schedule.save(widget.id)
        if value.paused { bulkRequested = false }
        if !previous.automatic && value.automatic { lastTick = nil }
        if (trigger == .automatic && !value.automatic) || (trigger == .all && value.paused) {
            runner.cancel()
            runner = Runner()
        }
    }

    func refresh(using current: Runner) async {
        guard !retired, current === runner, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let result: ([Row], Data) = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async { [widget] in
                    continuation.resume(with: Result {
                        let data = try current.run(widget.source)
                        return (try widget.map(data), data)
                    })
                }
            }
            guard !retired, current === runner else { return }
            rows = result.0
            lastOutput = result.1
            updated = .now
            issue = nil
        } catch {
            guard !retired, current === runner else { return }
            issue = error as? Issue ?? .mapping
        }
    }
}

struct Card: View {
    let monitor: Monitor
    let refresh: (() -> Void)?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var hovering = false
    private var widget: Widget { monitor.widget }
    private var style: Appearance { widget.appearance ?? Appearance() }
    private var tint: Color { Appearance.color(style.tint) ?? (widget.layout == .progress ? .mint : .cyan) }
    private var dark: Bool { style.scheme == .system ? scheme == .dark : style.scheme != .light }
    private var ink: Color { Appearance.color(style.textColor) ?? .primary }
    private var first: String { monitor.rows.first?.text ?? "—" }

    var body: some View {
        VStack(alignment: .leading, spacing: monitor.issue == nil ? 8 : 3) {
            HStack(spacing: 7) {
                Image(systemName: widget.symbol ?? "chart.bar.fill").foregroundStyle(tint)
                Text(widget.title).font(.headline).lineLimit(1)
                Spacer()
                if refresh != nil && !monitor.schedule.automatic {
                    Image(systemName: monitor.schedule.paused ? "pause.circle.fill" : "hand.tap")
                        .foregroundStyle(tint)
                        .help(monitor.schedule.paused ? "Refresh paused" : "Manual only")
                        .accessibilityLabel(monitor.schedule.paused ? "Refresh paused" : "Manual only")
                }
                if hovering, let refresh {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        refresh()
                    }.labelStyle(.iconOnly).buttonStyle(.glass).disabled(monitor.busy).help("Refresh now")
                } else if let updated = monitor.updated, monitor.interval > 2 {
                    Text(updated.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                }
            }.frame(height: 26)
            if !monitor.rows.isEmpty {
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else if monitor.updated != nil {
                Text("No items").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else if monitor.issue == nil && !monitor.schedule.automatic && !monitor.busy {
                Button("Refresh Now") { refresh?() }.frame(maxHeight: .infinity)
            } else if monitor.issue == nil {
                ProgressView().controlSize(.small).frame(maxHeight: .infinity)
            }
            if let issue = monitor.issue {
                Label((monitor.updated == nil ? "" : "Stale · ") + issue.rawValue, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.yellow).lineLimit(2).layoutPriority(1)
            }
        }
        .padding(.horizontal, 19).padding(.vertical, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(ink)
        .background { surface }
        .environment(\.colorScheme, dark ? .dark : .light)
        .onHover { hovering = $0 }
        .contextMenu {
            if let refresh {
                Button("Refresh Now") { refresh() }
                RefreshControls(monitor: monitor)
                Divider()
                Button("Preview with Draft…") {
                    if let data = monitor.lastOutput { Preview.chooseDraft(data, updated: monitor.updated) }
                }.disabled(monitor.lastOutput == nil)
                Button("Export Draft PNG…") {
                    if let data = monitor.lastOutput { Preview.chooseDraft(data, updated: monitor.updated, export: true) }
                }.disabled(monitor.lastOutput == nil)
                Button("Show definition in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([Config.folder.appending(path: widget.id + ".json")])
                }
            }
        }
    }

    @ViewBuilder private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: style.cornerRadius ?? 24, style: .continuous)
        let base = Appearance.color(style.backgroundColor) ?? Color(white: dark ? 0.12 : 0.96)
        if opaque {
            shape.fill(base)
        } else if style.background != .transparent {
            ZStack {
                if style.background == .solid { shape.fill(base) }
                else {
                    shape.fill(.ultraThickMaterial)
                    if style.backgroundColor != nil { shape.fill(base.opacity(0.55)) }
                    shape.fill(LinearGradient(colors: [tint.opacity(0.17), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                shape.strokeBorder(.white.opacity(0.16), lineWidth: 1)
            }.opacity(style.opacity ?? 1)
        }
    }

    private func marker(_ row: Row) -> Color {
        guard let status = row.status else { return tint }
        return Appearance.color(widget.formatting?.statusColors?[status]) ?? tint
    }

    @ViewBuilder private func timestamp(_ date: Date, _ formatting: Formatting) -> some View {
        if formatting.dateFormat == "relative", refresh != nil {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text(formatting.dateString(date, now: context.date))
            }
        } else {
            Text(formatting.dateString(date, now: .now))
        }
    }

    private func line(_ row: Row) -> some View {
        HStack(spacing: 8) {
            Circle().fill(marker(row)).frame(width: 7, height: 7)
            if !row.text.isEmpty { Text(row.text).fixedSize(horizontal: false, vertical: true) }
            if let date = row.date, let formatting = widget.formatting {
                Spacer(minLength: 2)
                timestamp(date, formatting).foregroundStyle(ink.opacity(0.8)).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
            }
        }.font(style.fontSize.map { .system(size: $0) } ?? (widget.layout == .status ? .title3 : .body))
    }

    @ViewBuilder private var content: some View {
        switch widget.layout {
        case .metric:
            Text(first).font(.system(size: style.fontSize ?? 46, weight: .medium, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
        case .progress:
            HStack(spacing: 15) {
                ZStack {
                    Circle().stroke(tint.opacity(0.18), lineWidth: 6)
                    Circle().trim(from: 0, to: (Double(first) ?? 0) / 100)
                        .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                }.padding(4).frame(width: monitor.issue == nil ? 57 : 40, height: monitor.issue == nil ? 57 : 40).accessibilityHidden(true)
                Text(first + "%").font(.system(size: style.fontSize ?? 36, weight: .medium, design: .rounded)).monospacedDigit()
            }
        case .status:
            if let row = monitor.rows.first { line(row).lineLimit(2) }
        case .text:
            ScrollView {
                Text(monitor.rows.map(\.text).joined(separator: "\n")).font((style.fontSize.map { Font.system(size: $0) } ?? .body).monospaced())
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .list:
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(monitor.rows.enumerated()), id: \.offset) { _, row in
                        line(row)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

final class DesktopPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func mouseDown(with event: NSEvent) { performDrag(with: event) }
}

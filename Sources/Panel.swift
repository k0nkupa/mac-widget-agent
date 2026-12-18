import SwiftUI
import AppKit

@MainActor @Observable
final class Monitor {
    let widget: Widget
    let runner = Runner()
    var rows: [String] = []
    var issue: Issue?
    var updated: Date?
    var busy = false
    var nextTick = 0

    init(_ widget: Widget) { self.widget = widget }

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let result: [String] = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async { [widget, runner] in
                    continuation.resume(with: Result { try widget.map(runner.run(widget.source)) })
                }
            }
            rows = result
            updated = .now
            issue = nil
        } catch {
            issue = error as? Issue ?? .mapping
        }
    }
}

struct Card: View {
    let monitor: Monitor
    let refresh: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var hovering = false
    private var widget: Widget { monitor.widget }
    private var tint: Color { widget.layout == .progress ? .mint : .cyan }
    private var first: String { monitor.rows.first ?? "—" }

    var body: some View {
        VStack(alignment: .leading, spacing: monitor.issue == nil ? 8 : 3) {
            HStack(spacing: 7) {
                Image(systemName: widget.symbol ?? "chart.bar.fill").foregroundStyle(tint)
                Text(widget.title).font(.headline).lineLimit(1)
                Spacer()
                if hovering {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        refresh()
                    }.labelStyle(.iconOnly).buttonStyle(.glass).disabled(monitor.busy).help("Refresh now")
                } else if let updated = monitor.updated, widget.interval > 2 {
                    Text(updated, style: .time).font(.caption).foregroundStyle(.secondary)
                }
            }.frame(height: 26)
            if !monitor.rows.isEmpty {
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else if monitor.updated != nil {
                Text("No items").foregroundStyle(.secondary).frame(maxHeight: .infinity)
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
        .background {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            if opaque { shape.fill(Color(white: 0.12)) }
            else { shape.fill(.ultraThickMaterial) }
            shape.fill(LinearGradient(colors: [tint.opacity(0.17), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.strokeBorder(.white.opacity(0.16), lineWidth: 1)
        }
        .preferredColorScheme(.dark)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Refresh now") { refresh() }
            Button("Show definition in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([Config.folder.appending(path: widget.id + ".json")])
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch widget.layout {
        case .metric:
            Text(first).font(.system(size: 46, weight: .medium, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
        case .progress:
            HStack(spacing: 15) {
                ZStack {
                    Circle().stroke(tint.opacity(0.18), lineWidth: 6)
                    Circle().trim(from: 0, to: (Double(first) ?? 0) / 100)
                        .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                }.padding(4).frame(width: monitor.issue == nil ? 57 : 40, height: monitor.issue == nil ? 57 : 40).accessibilityHidden(true)
                Text(first + "%").font(.system(size: 36, weight: .medium, design: .rounded)).monospacedDigit()
            }
        case .status:
            Label(first, systemImage: "circle.fill").font(.title3).lineLimit(2)
        case .text:
            ScrollView {
                Text(monitor.rows.joined(separator: "\n")).font(.body.monospaced())
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .list:
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(monitor.rows.enumerated()), id: \.offset) { _, row in
                        HStack {
                            Circle().fill(tint).frame(width: 5, height: 5)
                            Text(row).fixedSize(horizontal: false, vertical: true)
                        }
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

import Foundation
import CoreFoundation

struct Source: Codable, Equatable, Sendable {
    let executable: String
    let arguments: [String]
    var directory: String?

    static func == (lhs: Source, rhs: Source) -> Bool {
        lhs.executable.utf8.elementsEqual(rhs.executable.utf8)
            && (lhs.directory ?? "").utf8.elementsEqual((rhs.directory ?? "").utf8)
            && lhs.arguments.elementsEqual(rhs.arguments) { $0.utf8.elementsEqual($1.utf8) }
    }
}

enum Layout: String, Codable, Sendable { case metric, progress, text, status, list, summary, table }
enum Format: String, Codable, Sendable { case text, json }

struct Widget: Codable, Equatable, Sendable {
    let id, title: String
    let source: Source
    let layout: Layout
    let format: Format
    let field: String
    let interval: Int
    let enabled: Bool
    var width: Int?
    var height: Int?
    var symbol: String?
    var appearance: Appearance?
    var formatting: Formatting?

    var size: NSSize {
        if layout == .summary || layout == .table { return NSSize(width: width ?? 374, height: height ?? 194) }
        return NSSize(width: width ?? 265, height: height ?? (layout == .list ? 210 : 133))
    }

    static let examples = [
        Widget(id: "clock", title: "Local time", source: Source(executable: "/bin/date", arguments: ["+%H:%M:%S"]), layout: .metric, format: .text,
               field: "", interval: 1, enabled: true, symbol: "clock.fill"),
        Widget(id: "disk", title: "Data volume", source: Source(executable: "/bin/df", arguments: ["-k", "/System/Volumes/Data"]), layout: .progress, format: .text,
               field: "1.4", interval: 30, enabled: true, symbol: "internaldrive.fill")
    ]

    var hasValidInput: Bool {
        guard source.executable.hasPrefix("/"), source.directory?.hasPrefix("/") != false,
              !([source.executable, source.directory ?? ""] + source.arguments).contains(where: { $0.utf8.contains(0) })
        else { return false }
        if layout == .summary || layout == .table { return format == .json }
        if format == .json || field.isEmpty { return true }
        let parts = field.components(separatedBy: ".")
        return parts.count <= 2 && parts.allSatisfy { (Int($0) ?? -1) >= 0 }
    }

    func map(_ data: Data) throws -> [Row] {
        let parts = field.isEmpty ? [] : field.components(separatedBy: ".")
        var value: Any
        switch format {
        case .text:
            guard let raw = String(data: data, encoding: .utf8) else { throw Issue.mapping }
            let lines = raw.split(whereSeparator: \.isNewline).map(String.init)
            guard parts.count <= 2 else { throw Issue.mapping }
            value = lines
            for (i, part) in parts.enumerated() {
                let values = i == 0 ? lines : (value as? String ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
                guard let n = Int(part), values.indices.contains(n) else { throw Issue.mapping }
                value = values[n]
            }
        case .json:
            value = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
            for key in parts {
                if let next = (value as? [String: Any])?[key] { value = next }
                else if let array = value as? [Any], let n = Int(key), array.indices.contains(n) { value = array[n] }
                else { throw Issue.mapping }
            }
        }
        if layout == .summary || layout == .table {
            guard let objects = value as? [[String: Any]] else { throw Issue.mapping }
            return try objects.prefix(40).map { object in
                guard let label = object["label"] as? String, !label.isEmpty,
                      let value = object["value"] as? String, !value.isEmpty else { throw Issue.mapping }
                let date = try Formatting.parseDate(object["startTime"])
                return Row(text: String(label.prefix(512)), date: date, value: String(value.prefix(512)),
                           alert: object["alert"] as? Bool ?? false, symbol: object["symbol"] as? String)
            }
        }
        let rows = try (value as? [Any] ?? [value]).prefix(40).map { item -> Row in
            if let formatting, layout == .list || layout == .status {
                if let separator = formatting.separator {
                    guard let string = item as? String else { throw Issue.mapping }
                    return try formatting.separated(string, by: separator)
                }
                if let object = item as? [String: Any] { return try formatting.row(object) }
                guard formatting.labelField == nil, formatting.statusField == nil,
                      formatting.dateField == nil else { throw Issue.mapping }
            }
            if let s = item as? String {
                return Row(text: layout == .progress ? s : String(s.prefix(512)), status: s)
            }
            if let n = item as? NSNumber {
                let value = CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "true" : "false") : n.stringValue
                return Row(text: value, status: value)
            }
            throw Issue.mapping
        }
        if layout == .list || layout == .text { return rows }
        guard let first = rows.first?.text, !first.isEmpty || rows.first?.date != nil else { throw Issue.mapping }
        if layout == .progress {
            let number = first.hasSuffix("%") ? String(first.dropLast()) : first
            guard let percent = Double(number),
                  (0...100).contains(percent) else { throw Issue.mapping }
            return [Row(text: String(format: "%.0f", percent))]
        }
        return rows
    }
}

enum Issue: String, Error {
    case missing = "Check command and folder"
    case failed = "Check command or sign-in"
    case timeout = "Command timed out"
    case large = "Output exceeds 64 KB"
    case mapping = "Check output format and field"

}

enum Config {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Mac Widget Agent", directoryHint: .isDirectory)
    static let folder = root.appending(path: "Widgets", directoryHint: .isDirectory)

    static func prepare() throws {
        let fm = FileManager.default
        let first = !fm.fileExists(atPath: folder.path)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if first {
            for widget in Widget.examples {
                try encoder.encode(widget).write(to: folder.appending(path: widget.id + ".json"), options: .withoutOverwriting)
            }
        }
    }
}

struct Definitions: Sendable {
    var widgets: [Widget] = []
    var error = ""

    static func load() -> Definitions {
        guard let files = try? FileManager.default.contentsOfDirectory(at: Config.folder,
            includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else {
            return Definitions(error: "Cannot read Widgets folder")
        }
        var result = Definitions()
        var invalid: [String] = []
        for file in files.sorted(by: { $0.path < $1.path }) where file.pathExtension == "json" {
            guard let w = try? readWidget(file), w.id + ".json" == file.lastPathComponent else {
                invalid.append(file.lastPathComponent)
                continue
            }
            if w.enabled { result.widgets.append(w) }
        }
        if !invalid.isEmpty { result.error = "Invalid widget · " + invalid.joined(separator: ", ") }
        return result
    }

    static func readWidget(_ url: URL) throws -> Widget {
        let w = try JSONDecoder().decode(Widget.self, from: readFile(url))
        guard w.hasValidInput, w.appearance?.valid != false, w.formatting?.valid != false,
              w.id.range(of: "^[a-z0-9_-]{1,64}$", options: .regularExpression) != nil,
              (1...86400).contains(w.interval), (220...900).contains(w.size.width),
              (130...800).contains(w.size.height) else { throw Issue.mapping }
        return w
    }

    static func readFile(_ url: URL) throws -> Data {
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Issue.missing }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 65536 else { throw Issue.large }
        let data = try file.read(upToCount: 65537) ?? Data()
        guard data.count <= 65536 else { throw Issue.large }
        return data
    }
}

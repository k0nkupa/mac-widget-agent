import SwiftUI

struct Appearance: Codable, Equatable, Sendable {
    enum Background: String, Codable { case glass, solid, transparent }
    enum Scheme: String, Codable { case dark, light, system }
    var background: Background?
    var scheme: Scheme?
    var tint: String?
    var backgroundColor: String?
    var textColor: String?
    var opacity: Double?
    var cornerRadius: Double?
    var fontSize: Double?

    var valid: Bool {
        (0...1).contains(opacity ?? 1) && (0...80).contains(cornerRadius ?? 24)
            && (9...72).contains(fontSize ?? 13)
            && [tint, backgroundColor, textColor].compactMap { $0 }.allSatisfy { Self.color($0) != nil }
    }

    static func color(_ name: String?) -> Color? {
        guard let name else { return nil }
        switch name.lowercased() {
        case "red": return .red
        case "green": return .green
        case "orange": return .orange
        case "yellow": return .yellow
        case "mint": return .mint
        case "cyan": return .cyan
        case "blue": return .blue
        case "purple": return .purple
        case "pink": return .pink
        case "white": return .white
        case "black": return .black
        case "gray": return .gray
        default:
            guard name.first == "#", name.utf8.count == 7,
                  name.dropFirst().allSatisfy(\.isHexDigit),
                  let rgb = UInt32(name.dropFirst(), radix: 16) else { return nil }
            return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                         blue: Double(rgb & 255) / 255)
        }
    }
}

struct Row: Sendable {
    let text: String
    var status: String?
    var date: Date?
    var value: String = ""
    var alert = false
    var symbol: String?
}

struct Formatting: Codable, Equatable, Sendable {
    var separator: String?
    var labelField: String?
    var statusField: String?
    var dateField: String?
    var dateFormat: String?
    var timeZone: String?
    var statusColors: [String: String]?

    var valid: Bool {
        let keys = [labelField, statusField, dateField].compactMap { $0 }
        guard Set(keys).count == keys.count, !keys.contains("") else { return false }
        if let separator, separator.isEmpty || !keys.isEmpty { return false }
        if let timeZone, TimeZone(identifier: timeZone) == nil { return false }
        if let dateFormat, !(1...96).contains(dateFormat.count) { return false }
        return statusColors?.values.allSatisfy { Appearance.color($0) != nil } ?? true
    }

    func dateString(_ date: Date, now: Date) -> String {
        if dateFormat == "relative" {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .abbreviated
            return formatter.localizedString(for: date, relativeTo: now)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone.flatMap(TimeZone.init(identifier:)) ?? .current
        formatter.dateFormat = dateFormat ?? "dd MMM, h:mm a"
        return formatter.string(from: date)
    }

    func separated(_ value: String, by separator: String) throws -> Row {
        guard let split = value.range(of: separator, options: .backwards) else { throw Issue.mapping }
        return try row(["status": String(value[..<split.lowerBound]).trimmingCharacters(in: .whitespaces),
                        "startTime": String(value[split.upperBound...]).trimmingCharacters(in: .whitespaces)])
    }

    func row(_ object: [String: Any]) throws -> Row {
        func value(_ explicit: String?, defaultKey: String) -> Any? {
            if let explicit { return object[explicit] }
            if [labelField, statusField, dateField].contains(defaultKey) { return nil }
            return object[defaultKey]
        }
        let status = value(statusField, defaultKey: "status") as? String
        let label = value(labelField, defaultKey: "label") as? String
        let timestamp = value(dateField, defaultKey: "startTime")
        guard (labelField == nil || label != nil), (statusField == nil || status != nil),
              (dateField == nil || timestamp != nil) else { throw Issue.mapping }
        let date = try Self.parseDate(timestamp)
        let text = [label, status].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        guard !text.isEmpty || date != nil else { throw Issue.mapping }
        return Row(text: String(text.prefix(512)), status: status, date: date)
    }

    static func parseDate(_ timestamp: Any?) throws -> Date? {
        var date: Date?
        if let timestamp {
            guard let raw = timestamp as? String,
                  let match = raw.wholeMatch(of: /([0-9]{4}-[0-9]{2}-[0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:[.][0-9]+)?(?:Z|[+-](?:[01][0-9]|2[0-3]):?[0-5][0-9])/)
            else { throw Issue.mapping }
            let calendarDate = DateFormatter()
            calendarDate.locale = Locale(identifier: "en_US_POSIX")
            calendarDate.timeZone = TimeZone.gmt
            calendarDate.dateFormat = "yyyy-MM-dd"
            calendarDate.isLenient = false
            guard calendarDate.date(from: String(match.1)) != nil else { throw Issue.mapping }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            date = iso.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
            guard date != nil else { throw Issue.mapping }
        }
        return date
    }
}

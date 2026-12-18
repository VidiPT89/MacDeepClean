import Foundation

public struct CategoryTotal: Codable, Sendable, Hashable {
    public var category: CleanCategory
    public var bytes: Int64
    public var items: Int

    public init(category: CleanCategory, bytes: Int64, items: Int) {
        self.category = category
        self.bytes = bytes
        self.items = items
    }
}

/// One cleanup the user ran.
public struct HistoryEntry: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var date: Date
    public var bytesFreed: Int64
    public var itemCount: Int
    public var categories: [CategoryTotal]
    /// What went to the Trash and where it came from, so it can be put back. Absent in older entries.
    public var items: [TrashedItem]?

    /// The largest items of a cleanup are remembered; beyond this the file would only grow.
    public static let rememberedItems = 500

    public init(id: UUID = UUID(), date: Date = Date(), bytesFreed: Int64, itemCount: Int, categories: [CategoryTotal],
                items: [TrashedItem]? = nil) {
        self.id = id
        self.date = date
        self.bytesFreed = bytesFreed
        self.itemCount = itemCount
        self.categories = categories
        self.items = items
    }

    public init(report: CleanReport, date: Date = Date()) {
        let trashed = report.outcomes.compactMap { outcome -> TrashedItem? in
            guard outcome.result == .removed, let url = outcome.trashedURL else { return nil }
            return TrashedItem(originalPath: outcome.item.url.path, trashedPath: url.path, size: outcome.item.size,
                               category: outcome.item.category, fileID: outcome.trashedFileID)
        }
        .sorted { $0.size > $1.size }
        self.init(date: date, bytesFreed: report.bytesFreed, itemCount: report.removedCount,
                  categories: report.totalsByCategory,
                  items: trashed.isEmpty ? nil : Array(trashed.prefix(Self.rememberedItems)))
    }

    /// Takes an item that was put back out of the entry, so the totals only count what is still gone.
    public mutating func markRestored(_ item: TrashedItem) {
        guard let index = items?.firstIndex(of: item) else { return }
        items?.remove(at: index)
        bytesFreed = max(0, bytesFreed - item.size)
        itemCount = max(0, itemCount - 1)
        if let total = categories.firstIndex(where: { $0.category == item.category }) {
            categories[total].bytes = max(0, categories[total].bytes - item.size)
            categories[total].items = max(0, categories[total].items - 1)
            if categories[total].items == 0 { categories.remove(at: total) }
        }
    }
}

/// Keeps the cleanup history in a JSON file on the Mac.
public struct HistoryStore: Sendable {
    public static let currentVersion = 2
    public let file: URL

    public init(file: URL) { self.file = file }

    private struct Document: Encodable {
        var version: Int
        var entries: [HistoryEntry]
    }

    /// Reads what it can: one entry this version does not understand must not cost the others.
    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    private struct ReadDocument: Decodable {
        var version: Int
        var entries: [Lossy<HistoryEntry>]
    }

    /// Keeps a copy of a file that could not be read in full, so the next save does not erase what it held.
    private func setAside() {
        let copy = file.deletingLastPathComponent()
            .appendingPathComponent("history.unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.copyItem(at: file, to: copy)
    }

    /// Format of the first version of the file: a bare list, without the per-category detail.
    private struct LegacyEntry: Codable {
        var date: Date
        var bytes: Int64
        var items: Int
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    /// Entries, most recent first. Old files are converted and saved in the current format.
    public func load() -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        if let document = try? Self.decoder.decode(ReadDocument.self, from: data) {
            let entries = document.entries.compactMap(\.value)
            if entries.count < document.entries.count { setAside() }
            return entries.sorted { $0.date > $1.date }
        }
        if let legacy = try? Self.decoder.decode([LegacyEntry].self, from: data) {
            let migrated = legacy.map {
                HistoryEntry(date: $0.date, bytesFreed: $0.bytes, itemCount: $0.items, categories: [])
            }
            try? save(migrated)
            return migrated.sorted { $0.date > $1.date }
        }
        setAside()
        return []
    }

    public func save(_ entries: [HistoryEntry]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.encoder.encode(Document(version: Self.currentVersion, entries: entries))
        try data.write(to: file, options: .atomic)
    }

    @discardableResult
    public func append(_ entry: HistoryEntry) throws -> [HistoryEntry] {
        var entries = load()
        entries.insert(entry, at: 0)
        try save(entries)
        return entries
    }

    /// Saves a changed entry. An entry with nothing left in it is dropped.
    @discardableResult
    public func replace(_ entry: HistoryEntry) throws -> [HistoryEntry] {
        var entries = load()
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return entries }
        if entry.itemCount > 0 { entries[index] = entry } else { entries.remove(at: index) }
        try save(entries)
        return entries
    }

    public func clear() throws {
        if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }

    /// Space recovered per month, oldest first.
    public static func monthlyTotals(_ entries: [HistoryEntry], calendar: Calendar = .current) -> [(month: Date, bytes: Int64)] {
        var totals: [Date: Int64] = [:]
        for entry in entries {
            let month = calendar.date(from: calendar.dateComponents([.year, .month], from: entry.date)) ?? entry.date
            totals[month, default: 0] += entry.bytesFreed
        }
        return totals.sorted { $0.key < $1.key }.map { (month: $0.key, bytes: $0.value) }
    }
}

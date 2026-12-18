import Foundation

/// An item a cleanup moved to the Trash, and where it used to be.
public struct TrashedItem: Codable, Sendable, Hashable, Identifiable {
    public var id: String { trashedPath }
    public var originalPath: String
    public var trashedPath: String
    public var size: Int64
    public var category: CleanCategory
    /// The file number the item had in the Trash. Another item that later takes the same name there has a different one.
    public var fileID: UInt64?

    public init(originalPath: String, trashedPath: String, size: Int64, category: CleanCategory, fileID: UInt64? = nil) {
        self.originalPath = originalPath
        self.trashedPath = trashedPath
        self.size = size
        self.category = category
        self.fileID = fileID
    }

    public var name: String { URL(fileURLWithPath: originalPath).lastPathComponent }
}

public enum RestoreError: String, Error, Sendable, CaseIterable {
    /// The Trash was emptied, or the item was taken out of it by hand.
    case noLongerInTrash
    /// Something else now sits where the item used to be. It is never overwritten.
    case placeTaken
    /// The record does not point into a Trash folder, or points back to a place the app does not clean.
    case notAllowed
    case failed
}

/// Puts items back from the Trash to where they were. It only ever moves out of a Trash folder,
/// into a place the app could have cleaned, and never on top of something that exists.
public struct Restorer: Sendable {
    public let root: FileSystemRoot

    public init(root: FileSystemRoot) { self.root = root }

    /// The parent folder is resolved, the item itself is not: a trashed link must stay a link.
    private func resolved(_ path: String) -> URL {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        return url.deletingLastPathComponent().canonical.appendingPathComponent(url.lastPathComponent)
    }

    private func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// Nil when the item can be put back now.
    public func problem(with item: TrashedItem) -> RestoreError? {
        let source = resolved(item.trashedPath)
        let destination = resolved(item.originalPath)
        guard root.trashLocations.contains(where: { source.isInside($0.canonical) }) else { return .notAllowed }
        let allowed = [root.home] + root.applicationDirs + [root.volumes]
        guard allowed.contains(where: { destination.isInside($0.canonical) }),
              !root.trashLocations.contains(where: { destination.isSameOrInside($0.canonical) }) else { return .notAllowed }
        if let base = root.sandboxBase, !(source.isInside(base) && destination.isInside(base)) { return .notAllowed }
        guard exists(source) else { return .noLongerInTrash }
        if let expected = item.fileID, Cleaner.fileID(source) != expected { return .noLongerInTrash }
        guard !exists(destination) else { return .placeTaken }
        return nil
    }

    public func restore(_ item: TrashedItem) throws {
        if let problem = problem(with: item) { throw problem }
        let fm = FileManager.default
        let source = resolved(item.trashedPath)
        let destination = URL(fileURLWithPath: item.originalPath).standardizedFileURL
        do {
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            // moveItem refuses to replace an existing item, so a file created meanwhile is safe.
            try fm.moveItem(at: source, to: destination)
        } catch {
            throw exists(destination) && exists(source) ? RestoreError.placeTaken : RestoreError.failed
        }
    }
}

/// Writes the cleanup history to a file the user chose. Paths are left out unless asked for.
public enum HistoryExport {
    public enum Format: String, Sendable, CaseIterable {
        case csv, json
    }

    private struct File: Encodable {
        var path: String
        var bytes: Int64
        var category: String
    }

    private struct Cleanup: Encodable {
        var date: Date
        var bytes: Int64
        var items: Int
        var categories: [CategoryTotal]
        var files: [File]?
    }

    public static func data(_ entries: [HistoryEntry], format: Format, includePaths: Bool) throws -> Data {
        switch format {
        case .json:
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(entries.map { entry in
                Cleanup(date: entry.date, bytes: entry.bytesFreed, items: entry.itemCount, categories: entry.categories,
                        files: includePaths ? (entry.items ?? []).map {
                            File(path: $0.originalPath, bytes: $0.size, category: $0.category.rawValue)
                        } : nil)
            })
        case .csv:
            let stamp = ISO8601DateFormatter()
            var rows = [(includePaths ? ["date", "type", "category", "items", "bytes", "path"]
                                      : ["date", "type", "category", "items", "bytes"]).joined(separator: ",")]
            func add(_ fields: [String], path: String?) {
                rows.append((fields + (includePaths ? [path ?? ""] : [])).map(field).joined(separator: ","))
            }
            for entry in entries {
                let date = stamp.string(from: entry.date)
                add([date, "cleanup", "", String(entry.itemCount), String(entry.bytesFreed)], path: nil)
                for total in entry.categories {
                    add([date, "category", total.category.rawValue, String(total.items), String(total.bytes)], path: nil)
                }
                guard includePaths else { continue }
                for item in entry.items ?? [] {
                    add([date, "file", item.category.rawValue, "1", String(item.size)], path: item.originalPath)
                }
            }
            return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
        }
    }

    /// Quotes a value when needed, and stops a spreadsheet from reading a file name as a formula.
    static func field(_ value: String) -> String {
        var value = value
        if let first = value.first, "=+-@\t\r".contains(first) { value = "'" + value }
        guard value.contains(where: { ",\"\r\n".contains($0) }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

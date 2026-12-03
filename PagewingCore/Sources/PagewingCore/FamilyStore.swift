import Foundation

/// Saves everything as one JSON file in the app's Application Support folder, on this device only.
/// Nothing is synced to a Pagewing server (there isn't one); the file is part of the family's own device backup.
public struct FamilyStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static func defaultURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pagewing", isDirectory: true)
        return dir.appendingPathComponent("family.json")
    }

    public func load() -> FamilyData {
        guard let data = try? Data(contentsOf: url) else { return FamilyData() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(FamilyData.self, from: data)
        } catch {
            // Keep the unreadable file instead of overwriting it with an empty family.
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
            try? FileManager.default.copyItem(at: url, to: backup)
            return FamilyData()
        }
    }

    public func save(_ family: FamilyData) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(family)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}

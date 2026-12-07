import Foundation

/// Keeps the list on this Mac: the list file, a safety copy of the list before the last change,
/// and one dated copy per day (the list before that day's first change) for 30 days.
public struct LibraryStore {
    public static let keepDays = 30

    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    public var file: URL { folder.appendingPathComponent("shortcuts.json") }
    public var backup: URL { folder.appendingPathComponent("shortcuts-safety-copy.json") }
    public var copies: URL { folder.appendingPathComponent("Safety copies", isDirectory: true) }

    /// Where a loaded list came from.
    public enum Source: Equatable { case file, safetyCopy, dailyCopy(String), nothing }

    public struct Loaded {
        /// nil = no good list anywhere (a first start).
        public let library: ShortcutLibrary?
        public let source: Source
        /// A list file that could not be used and was put aside, never overwritten.
        public let setAside: URL?
        /// The list file was written by a newer version of the app: it is left untouched and never overwritten.
        public let newerVersion: Bool
        /// Fingerprint of the list file as read (nil when the list did not come from the file).
        public let fingerprint: String?
        public init(library: ShortcutLibrary?, source: Source, setAside: URL?,
                    newerVersion: Bool = false, fingerprint: String? = nil) {
            self.library = library; self.source = source; self.setAside = setAside
            self.newerVersion = newerVersion; self.fingerprint = fingerprint
        }
    }

    public struct SaveResult: Equatable {
        /// Fingerprint of the list file just written.
        public let fingerprint: String
        /// Set when the file on disk had been changed by something else: a copy of those bytes.
        public let changedOutside: URL?
        public init(fingerprint: String, changedOutside: URL? = nil) {
            self.fingerprint = fingerprint; self.changedOutside = changedOutside
        }
    }

    public struct ReplaceResult: Equatable {
        public let before: URL
        public let save: SaveResult
    }

    public enum SaveError: Error, Equatable {
        case emptyOverGoodList
        /// The list file on disk is from a newer app version; nothing is written.
        case newerVersionOnDisk
        /// The safety copy could not be written; the list file was not touched.
        case safetyCopyFailed
    }

    /// FNV-1a over the bytes, as 16 hex digits.
    public static func fingerprint(of data: Data) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in data { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return String(format: "%016llx", h)
    }

    /// Fingerprint of the list file's bytes; nil when there is no file.
    public func fingerprint() -> String? {
        (try? Data(contentsOf: file)).map(Self.fingerprint(of:))
    }

    /// The "version" a JSON list file states, even when the rest cannot be decoded.
    static func diskVersion(_ data: Data) -> Int? {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["version"] as? Int
    }

    private var fm: FileManager { .default }

    /// A list that can be read and has at least one app. The app only ever hides things,
    /// so a real list is never empty: "no apps at all" means a damaged file.
    static func good(_ url: URL) -> ShortcutLibrary? {
        guard let data = try? Data(contentsOf: url),
              let lib = try? ShortcutLibrary.decode(data), !lib.groups.isEmpty else { return nil }
        return lib
    }

    /// The dated copies' file names, newest first.
    public func dailyCopyNames() -> [String] {
        ((try? fm.contentsOfDirectory(atPath: copies.path)) ?? [])
            .filter { $0.hasPrefix("shortcuts-") && $0.hasSuffix(".json") }
            .sorted(by: >)
    }

    public func load(now: Date = Date()) -> Loaded {
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: file), let v = Self.diskVersion(data), v > ShortcutLibrary.currentVersion {
            let lib = try? ShortcutLibrary.decode(data)
            return Loaded(library: lib, source: lib == nil ? .nothing : .file, setAside: nil,
                          newerVersion: true, fingerprint: Self.fingerprint(of: data))
        }
        if let data = try? Data(contentsOf: file), let lib = try? ShortcutLibrary.decode(data), !lib.groups.isEmpty {
            return Loaded(library: lib, source: .file, setAside: nil, fingerprint: Self.fingerprint(of: data))
        }
        var aside: URL?
        if fm.fileExists(atPath: file.path) {
            let to = folder.appendingPathComponent("shortcuts-unreadable-\(Int(now.timeIntervalSince1970)).json")
            if (try? fm.moveItem(at: file, to: to)) != nil { aside = to }
        }
        if let lib = Self.good(backup) { return Loaded(library: lib, source: .safetyCopy, setAside: aside) }
        for name in dailyCopyNames() {
            if let lib = Self.good(copies.appendingPathComponent(name)) {
                let day = String(name.dropFirst("shortcuts-".count).dropLast(".json".count))
                return Loaded(library: lib, source: .dailyCopy(day), setAside: aside)
            }
        }
        return Loaded(library: nil, source: .nothing, setAside: aside)
    }

    /// Writes the list. Before that, a good list file is copied to the safety copy and,
    /// once per day, to a dated copy. An empty list never replaces a good one; a list file from a
    /// newer app version is never overwritten. When `lastKnown` is given and the file on disk is not
    /// what that fingerprint describes, the file's bytes are first kept in "shortcuts-changed-outside-…".
    @discardableResult
    public func save(_ lib: ShortcutLibrary, lastKnown: String? = nil,
                     now: Date = Date(), calendar: Calendar = .current) throws -> SaveResult {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try lib.encoded()
        let onDisk = try? Data(contentsOf: file)
        if let d = onDisk, let v = Self.diskVersion(d), v > ShortcutLibrary.currentVersion {
            throw SaveError.newerVersionOnDisk
        }
        let goodOnDisk = Self.good(file) != nil
        if goodOnDisk && lib.groups.isEmpty { throw SaveError.emptyOverGoodList }
        var outside: URL?
        if let known = lastKnown, let d = onDisk, Self.fingerprint(of: d) != known {
            outside = try keepOutsideChange(d, now: now)
        }
        if goodOnDisk {
            try? fm.createDirectory(at: copies, withIntermediateDirectories: true)
            let today = copies.appendingPathComponent(Self.copyName(now, calendar: calendar))
            if !fm.fileExists(atPath: today.path) {
                try? fm.copyItem(at: file, to: today)
                for old in Self.namesToDelete(dailyCopyNames()) {
                    try? fm.removeItem(at: copies.appendingPathComponent(old))
                }
            }
            try writeSafetyCopy()
        }
        try data.write(to: file, options: .atomic)
        return SaveResult(fingerprint: Self.fingerprint(of: data), changedOutside: outside)
    }

    /// The safety copy is made as a temporary file first and swapped in, so there is always one.
    private func writeSafetyCopy() throws {
        let tmp = folder.appendingPathComponent("shortcuts-safety-copy.tmp")
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: backup.path, isDirectory: &isDir), isDir.boolValue { throw SaveError.safetyCopyFailed }
        do {
            try? fm.removeItem(at: tmp)
            try fm.copyItem(at: file, to: tmp)
            if fm.fileExists(atPath: backup.path) {
                _ = try fm.replaceItemAt(backup, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: backup)
            }
        } catch {
            try? fm.removeItem(at: tmp)
            throw SaveError.safetyCopyFailed
        }
    }

    /// Keeps the bytes someone else wrote in the list file: "shortcuts-changed-outside-<seconds>.json",
    /// never overwriting an older one. Not a Safety copies name, so clearing and recovery never touch it.
    private func keepOutsideChange(_ data: Data, now: Date) throws -> URL {
        let base = "shortcuts-changed-outside-\(Int(now.timeIntervalSince1970))"
        var url = folder.appendingPathComponent(base + ".json")
        var n = 2
        while fm.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base)-\(n).json"); n += 1
        }
        try data.write(to: url, options: .withoutOverwriting)
        return url
    }

    /// "shortcuts-2026-11-16.json"
    public static func copyName(_ day: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "shortcuts-%04d-%02d-%02d.json", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The name offered for an export: "AMS Shortcut Overview list 2026-11-16.json".
    public static func exportName(_ day: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "AMS Shortcut Overview list %04d-%02d-%02d.json", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Writes the whole list (learned and removed ones too) to a file of the user's choice.
    /// Same form as the app's own list file. Changes nothing in the list.
    public static func export(_ lib: ShortcutLibrary, to url: URL) throws {
        try lib.encoded().write(to: url, options: .atomic)
    }

    // MARK: Bring a list back in

    public enum ImportError: Error, Equatable { case notAList }

    /// Reads a list file someone chose. Refused when it cannot be read, holds no apps,
    /// or an app in it has no name (a file that is not one of this app's lists).
    public static func readList(at url: URL) throws -> ShortcutLibrary {
        guard let lib = good(url),
              !lib.groups.contains(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else { throw ImportError.notAList }
        return lib
    }

    /// "before-bringing-in-2026-11-16-152233.json" — the list as it was before a bring-in.
    /// Not a "shortcuts-…" name on purpose: the 30-day clearing and the automatic recovery never touch it.
    public static func beforeName(_ now: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        return String(format: "before-bringing-in-%04d-%02d-%02d-%02d%02d%02d.json",
                      c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    /// Replaces the list. First the current list is written as its own "before" file in
    /// "Safety copies"; if that fails, nothing is replaced. Returns the "before" file.
    @discardableResult
    public func replace(with new: ShortcutLibrary, current: ShortcutLibrary, lastKnown: String? = nil,
                        now: Date = Date(), calendar: Calendar = .current) throws -> URL {
        try replaceDetailed(with: new, current: current, lastKnown: lastKnown, now: now, calendar: calendar).before
    }

    /// Same as `replace`, and also tells what the save did (new fingerprint, outside-change copy).
    public func replaceDetailed(with new: ShortcutLibrary, current: ShortcutLibrary, lastKnown: String? = nil,
                                now: Date = Date(), calendar: Calendar = .current) throws -> ReplaceResult {
        if new.groups.isEmpty { throw ImportError.notAList }
        if let d = try? Data(contentsOf: file), let v = Self.diskVersion(d), v > ShortcutLibrary.currentVersion {
            throw SaveError.newerVersionOnDisk
        }
        try fm.createDirectory(at: copies, withIntermediateDirectories: true)
        let before = copies.appendingPathComponent(Self.beforeName(now, calendar: calendar))
        try current.encoded().write(to: before, options: .atomic)
        let r = try save(new, lastKnown: lastKnown, now: now, calendar: calendar)
        return ReplaceResult(before: before, save: r)
    }

    /// The dated copies beyond the newest 30.
    public static func namesToDelete(_ names: [String], keep: Int = keepDays) -> [String] {
        Array(names.sorted(by: >).dropFirst(keep))
    }
}

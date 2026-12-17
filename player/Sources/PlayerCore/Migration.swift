import Foundation

/// Brings the library, reading places and settings across from the old name's home.
///
/// The old home is only read until the very last step, and the copy is checked against it before that, so any
/// failure, crash or quit before then leaves it whole and the next launch starts again.
public struct Migration {
    public enum Outcome: Equatable, Sendable { case alreadyDone, nothingToMove, moved(books: Int), oldAppOpen, failed(String) }

    /// In the new home once the move is whole.
    public static let marker = ".migrated"

    let old: URL
    let new: URL
    /// The old app's bundle ID; nil leaves preferences alone.
    public var oldPreferences: String?
    public var preferences: UserDefaults = .standard
    /// Trash by default, so nothing is deleted outright.
    public var discard: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// Called with the staging copy before it is checked; tests spoil it here.
    public var afterCopy: ((URL) throws -> Void)?

    public init(from old: URL, to new: URL) {
        self.old = old
        self.new = new
    }

    /// Why the move stopped, in a line.
    private struct Stop: Error { let why: String }

    private static let ignored: Set<String> = [".lock", ".DS_Store"]
    private var staging: URL { sibling(".migrating") }
    private var aside: URL { sibling(".replaced") }
    private func sibling(_ suffix: String) -> URL {
        new.deletingLastPathComponent().appending(path: new.lastPathComponent + suffix)
    }

    private func exists(_ url: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil }

    public func run() -> Outcome {
        let fm = FileManager.default
        // A crash between setting the new home aside and putting the copy in its place left its packs only there.
        if !exists(new), exists(aside) { try? fm.moveItem(at: aside, to: new) }
        if exists(new.appending(path: Self.marker)) { return .alreadyDone }
        if Library.isInside(new, old) || Library.isInside(old, new) { return .failed("The old and new homes overlap.") }

        guard exists(old) else { return finish(.nothingToMove, from: "nothing") }
        let names: [String]
        do { names = try fm.contentsOfDirectory(atPath: old.path) } catch { return .failed("Can't read the old library.") }

        // Without O_CREAT: a missing lock means no app has it, and the old home stays exactly as it was.
        let fd = open(old.appending(path: ".lock").path, O_RDONLY | O_CLOEXEC)
        if fd < 0 && errno != ENOENT { return .failed("Can't check whether the old app is open.") }
        // Let go on every way out, or the app opening the old home next would lock itself out.
        defer { if fd >= 0 { close(fd) } }
        if fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) != 0 {
            return errno == EWOULDBLOCK ? .oldAppOpen : .failed("Can't check whether the old app is open.")
        }
        if names.allSatisfy(Self.ignored.contains) { return finish(.nothingToMove, from: "nothing") }

        do {
            let books = try move(names.filter { !Self.ignored.contains($0) })
            return .moved(books: books)
        } catch let stop as Stop {
            try? fm.removeItem(at: staging)
            return .failed(stop.why)
        } catch {
            try? fm.removeItem(at: staging)
            return .failed(Self.oneLine(error.localizedDescription))
        }
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    /// Leaves the marker in a new home that has nothing to bring.
    private func finish(_ outcome: Outcome, from source: String) -> Outcome {
        do {
            try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
            try markerText(from: source).write(to: new.appending(path: Self.marker), atomically: true, encoding: .utf8)
            return outcome
        } catch {
            return .failed("Can't write to the new library folder.")
        }
    }

    private func markerText(from source: String) -> String {
        "\(ISO8601DateFormatter().string(from: .now))\nfrom \(source)\n"
    }

    /// The copy, its checks and the swap. Throws before anything in the old home or the new has changed.
    private func move(_ children: [String]) throws -> Int {
        let fm = FileManager.default
        if exists(new) {
            let held = (try? fm.contentsOfDirectory(atPath: new.path)) ?? ["?"]
            // Anything else is places or settings nobody can account for.
            guard held.allSatisfy({ ["books", ".lock", ".DS_Store"].contains($0) }) else {
                throw Stop(why: "The new library folder already holds its own data.")
            }
        }
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        for name in children {
            try fm.copyItem(at: old.appending(path: name), to: staging.appending(path: name))
        }
        try afterCopy?(staging)

        if let difference = try Self.firstDifference(old, staging, skipping: Self.ignored) {
            throw Stop(why: "The copy didn't match the original: \(difference).")
        }
        try checkDecodes()
        try followLibraryFolder()
        try keepNewerPacks()
        try carryPreferences()

        try markerText(from: old.path).write(to: staging.appending(path: Self.marker), atomically: true, encoding: .utf8)
        try swap()

        // The copy is whole: a trash that won't take the old home is not a failure.
        try? discard(old)
        if oldPreferences != nil, preferences === UserDefaults.standard, let id = oldPreferences {
            let plist = URL.libraryDirectory.appending(path: "Preferences/\(id).plist")
            if exists(plist) { try? discard(plist) }
        }
        return Library(root: new).books().count
    }

    /// The two files that hold places and choices read the same on both sides, not just byte for byte.
    private func checkDecodes() throws {
        func same<T: Decodable & Equatable>(_ file: String, as _: T.Type) throws {
            guard let data = try? Data(contentsOf: old.appending(path: file)),
                let was = try? JSONDecoder().decode(T.self, from: data)
            else { return }
            guard let copy = try? Data(contentsOf: staging.appending(path: file)),
                let now = try? JSONDecoder().decode(T.self, from: copy), now == was
            else { throw Stop(why: "\(file) came out different.") }
        }
        try same("progress.json", as: Library.Progress.self)
        try same("settings.json", as: Settings.self)
    }

    /// A folder chosen inside the old home is the same place in the new one; any other is left exactly as it is,
    /// also when it isn't there (an unplugged drive).
    private func followLibraryFolder() throws {
        let file = staging.appending(path: "library-folder")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
        let path = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        guard Library.isInside(folder, old) else { return }
        let inside = Library.resolved(folder).pathComponents.dropFirst(Library.resolved(old).pathComponents.count)
        let moved = inside.reduce(new) { $0.appending(path: $1) }
        try Data(moved.path.utf8).write(to: file, options: .atomic)
    }

    /// Packs made in the new home before the first launch (by the importer) are newer than the old home's,
    /// and any the old home lacks are kept too.
    private func keepNewerPacks() throws {
        let fm = FileManager.default
        let theirs = new.appending(path: "books")
        guard exists(theirs) else { return }
        let ours = staging.appending(path: "books")
        try fm.createDirectory(at: ours, withIntermediateDirectories: true)
        for name in try fm.contentsOfDirectory(atPath: theirs.path) where name != ".DS_Store" {
            let copy = ours.appending(path: name)
            if exists(copy) { try fm.removeItem(at: copy) }
            try fm.copyItem(at: theirs.appending(path: name), to: copy)
            if let difference = try Self.firstDifference(theirs.appending(path: name), copy, skipping: []) {
                throw Stop(why: "A pack made earlier came out different: \(difference).")
            }
        }
    }

    /// Each key the new domain lacks, read back to be sure.
    private func carryPreferences() throws {
        guard let id = oldPreferences, let was = preferences.persistentDomain(forName: id) else { return }
        var carried: [String: Any] = [:]
        for (key, value) in was where preferences.object(forKey: key) == nil {
            preferences.set(value, forKey: key)
            carried[key] = value
        }
        preferences.synchronize()
        for (key, value) in carried {
            guard let now = preferences.object(forKey: key), (now as AnyObject).isEqual(value) else {
                throw Stop(why: "A preference didn't carry across.")
            }
        }
    }

    /// The copy takes the new home's place; the old one waits aside until it has.
    private func swap() throws {
        let fm = FileManager.default
        let had = exists(new)
        if had {
            guard !exists(aside) else { throw Stop(why: "An earlier move left a folder in the way.") }
            try fm.moveItem(at: new, to: aside)
        }
        do {
            try fm.moveItem(at: staging, to: new)
        } catch {
            if had { try? fm.moveItem(at: aside, to: new) }
            throw Stop(why: "Couldn't put the new library folder in place.")
        }
        if had { try? discard(aside) }
    }

    // MARK: checking

    /// The first way two trees differ: paths, kinds, symlink targets, bytes. nil if they don't.
    static func firstDifference(_ source: URL, _ copy: URL, skipping: Set<String>) throws -> String? {
        let fm = FileManager.default
        let a = try fm.subpathsOfDirectory(atPath: source.path).filter { !skipping.contains($0) }.sorted()
        let b = try fm.subpathsOfDirectory(atPath: copy.path).sorted()
        if a != b {
            let (x, y) = (Set(a), Set(b))
            if let gone = a.first(where: { !y.contains($0) }) { return "\(gone) is missing" }
            return "\(b.first { !x.contains($0) } ?? "?") is extra"
        }
        var files: [String] = []
        for path in a {
            let (s, c) = (source.appending(path: path).path, copy.appending(path: path).path)
            let kind = try fm.attributesOfItem(atPath: s)[.type] as? FileAttributeType
            guard kind == (try fm.attributesOfItem(atPath: c)[.type] as? FileAttributeType) else { return "\(path) is a different kind" }
            if kind == .typeSymbolicLink {
                guard try fm.destinationOfSymbolicLink(atPath: s) == fm.destinationOfSymbolicLink(atPath: c) else {
                    return "\(path) points elsewhere"
                }
            } else if kind == .typeRegular {
                files.append(path)
            }
        }
        // Each pass writes its own slot, so the passes never share one.
        var slots = [String?](repeating: nil, count: files.count)
        slots.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: files.count) { i in
                if !sameBytes(source.appending(path: files[i]), copy.appending(path: files[i])) { out[i] = "\(files[i]) differs" }
            }
        }
        return slots.compactMap { $0 }.first
    }

    /// Read in pieces: a pack's chapters are many, not big, but a cover or a stray file might be.
    private static func sameBytes(_ a: URL, _ b: URL) -> Bool {
        guard let x = try? FileHandle(forReadingFrom: a), let y = try? FileHandle(forReadingFrom: b) else { return false }
        defer {
            try? x.close()
            try? y.close()
        }
        do {
            while true {
                // nil is the end of the file.
                let p = try x.read(upToCount: 1 << 20) ?? Data()
                let q = try y.read(upToCount: 1 << 20) ?? Data()
                if p != q { return false }
                if p.isEmpty { return true }
            }
        } catch {
            return false
        }
    }
}

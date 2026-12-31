import CryptoKit
import Foundation

/// Where the reader's other devices find a paper's lines, and leave theirs.
public struct SharedPlace: Sendable {
    let bookmark: Bookmark.ID
    let lines: any SharedLines

    public init(bookmark: Bookmark.ID, lines: any SharedLines) {
        self.bookmark = bookmark
        self.lines = lines
    }
}

/// The lines written on papers' sections, kept on this device by what is in the file, and shared with the reader's others, so that each
/// paper is sent once. Lines still being written are kept and shared too when they come, though whoever asked for them has gone.
public actor SectionLineStore {
    /// A paper whose lines are wanted.
    public struct Paper: Sendable {
        public let key: String
        public let sections: [PaperSection]
        public let text: PaperText

        public init(key: String, sections: [PaperSection], text: PaperText) {
            self.key = key
            self.sections = sections
            self.text = text
        }
    }

    private struct Record: Codable {
        /// Of the sections they were written for. Another version of the app may find others.
        let titles: [String]
        let lines: [Int: String]
    }

    private let folder: URL?
    private struct Answer {
        let lines: [Int: String]
        /// They came from the bookmark.
        var isShared = false
    }
    private var writing: [String: Task<Result<Answer, ExplainError>, Never>] = [:]
    /// A bookmark, with the file it has.
    private struct Spot: Hashable {
        let bookmark: Bookmark.ID
        let key: String
    }
    private var saving: [Spot: Task<Void, Never>] = [:]
    /// Those that have their lines, which are not looked at again while the app runs.
    private var settled: Set<Spot> = []
    private let patience: Duration
    /// Goes up when all is thrown away, so that nothing asked for before is kept after.
    private var emptied = 0

    /// How long the other devices' lines are waited for before the model is asked.
    static let patience = Duration.seconds(5)

    /// - Parameter folder: Nil to keep nothing.
    public init(folder: URL?) { self.init(folder: folder, patience: Self.patience) }

    init(folder: URL?, patience: Duration) {
        self.folder = folder
        self.patience = patience
    }

    /// The same for the same file, wherever it came from.
    public static func key(of file: Data) -> String { SHA256.hash(data: file).map { String(format: "%02x", $0) }.joined() }

    /// The lines on this device. If the others don't have them yet, they are saved for them.
    public func kept(for paper: Paper, sharing place: SharedPlace?) -> [Int: String]? {
        let lines = kept(for: paper)
        if let lines, let place { save(lines, for: paper, in: place) }
        return lines
    }

    func kept(for paper: Paper) -> [Int: String]? {
        guard let file = file(for: paper), let data = try? Data(contentsOf: file), let record = try? JSONDecoder().decode(Record.self, from: data),
              record.titles == paper.sections.map(\.title) else { return nil }
        return record.lines
    }

    /// Another device's lines, or else the model's. What is being asked already is waited for.
    public func lines(for paper: Paper, from model: any ExplainModel, sharing place: SharedPlace? = nil) async throws(ExplainError)
        -> [Int: String] {
        if let task = writing[paper.key] { return try await task.value.get().lines }
        let turn = emptied
        let task = Task { [patience] () -> Result<Answer, ExplainError> in
            if let place, let shared = await Self.shared(for: paper, in: place, within: patience) {
                return .success(Answer(lines: shared, isShared: true))
            }
            do throws(ExplainError) {
                // Signed out meanwhile.
                if Task.isCancelled { throw .failed }
                let lines = try await model.lines(for: paper.text)
                if lines.isEmpty { throw .failed }
                return .success(Answer(lines: lines))
            } catch { return .failure(error) }
        }
        writing[paper.key] = task
        let answer = await task.value
        if emptied == turn {
            writing[paper.key] = nil
            if case .success(let answer) = answer {
                keep(answer.lines, for: paper)
                if let place {
                    if answer.isShared {
                        settled.insert(Spot(bookmark: place.bookmark, key: paper.key))
                    } else {
                        save(answer.lines, for: paper, in: place)
                    }
                }
            }
        }
        return try answer.get().lines
    }

    /// With the account.
    public func empty() {
        emptied += 1
        writing.values.forEach { $0.cancel() }
        writing = [:]
        saving.values.forEach { $0.cancel() }
        saving = [:]
        settled = []
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: The other devices

    private static func shared(for paper: Paper, in place: SharedPlace, within patience: Duration) async -> [Int: String]? {
        let (answers, answer) = AsyncStream.makeStream(of: [Int: String]?.self)
        let look = Task {
            answer.yield(await place.lines.lines(of: place.bookmark, key: paper.key, titles: paper.sections.map(\.title)))
        }
        let clock = Task {
            try? await Task.sleep(for: patience)
            answer.yield(nil)
        }
        defer {
            look.cancel()
            clock.cancel()
        }
        // Whichever is first.
        for await lines in answers { return lines }
        return nil
    }

    private func save(_ lines: [Int: String], for paper: Paper, in place: SharedPlace) {
        let spot = Spot(bookmark: place.bookmark, key: paper.key)
        guard !settled.contains(spot), saving[spot] == nil else { return }
        let turn = emptied
        saving[spot] = Task {
            let shared = await place.lines.save(lines, of: place.bookmark, key: paper.key, titles: paper.sections.map(\.title))
            guard emptied == turn else { return }
            saving[spot] = nil
            // Without them it is tried again the next time.
            guard let shared else { return }
            settled.insert(spot)
            if shared != lines { keep(shared, for: paper) }
        }
    }

    private func file(for paper: Paper) -> URL? { folder?.appending(path: paper.key + ".json") }

    private func keep(_ lines: [Int: String], for paper: Paper) {
        guard let folder, let file = file(for: paper),
              let data = try? JSONEncoder().encode(Record(titles: paper.sections.map(\.title), lines: lines)) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

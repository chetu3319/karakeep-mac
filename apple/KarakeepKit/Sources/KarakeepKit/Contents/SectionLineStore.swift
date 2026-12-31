import CryptoKit
import Foundation

/// The lines written on papers' sections, kept on this device by what is in the file, so that each paper is sent once. Lines still
/// being written are kept too when they come, though whoever asked for them has gone.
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
    private var writing: [String: Task<Result<[Int: String], ExplainError>, Never>] = [:]
    /// Goes up when all is thrown away, so that nothing asked for before is kept after.
    private var emptied = 0

    /// - Parameter folder: Nil to keep nothing.
    public init(folder: URL?) { self.folder = folder }

    /// The same for the same file, wherever it came from.
    public static func key(of file: Data) -> String { SHA256.hash(data: file).map { String(format: "%02x", $0) }.joined() }

    public func kept(for paper: Paper) -> [Int: String]? {
        guard let file = file(for: paper), let data = try? Data(contentsOf: file), let record = try? JSONDecoder().decode(Record.self, from: data),
              record.titles == paper.sections.map(\.title) else { return nil }
        return record.lines
    }

    /// Asks the model, or waits for what it has been asked already.
    public func lines(for paper: Paper, from model: any ExplainModel) async throws(ExplainError) -> [Int: String] {
        if let task = writing[paper.key] { return try await task.value.get() }
        let turn = emptied
        let task = Task { () -> Result<[Int: String], ExplainError> in
            do throws(ExplainError) {
                let lines = try await model.lines(for: paper.text)
                if lines.isEmpty { throw .failed }
                return .success(lines)
            } catch { return .failure(error) }
        }
        writing[paper.key] = task
        let answer = await task.value
        if emptied == turn {
            writing[paper.key] = nil
            if case .success(let lines) = answer { keep(lines, for: paper) }
        }
        return try answer.get()
    }

    /// With the account.
    public func empty() {
        emptied += 1
        writing.values.forEach { $0.cancel() }
        writing = [:]
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private func file(for paper: Paper) -> URL? { folder?.appending(path: paper.key + ".json") }

    private func keep(_ lines: [Int: String], for paper: Paper) {
        guard let folder, let file = file(for: paper),
              let data = try? JSONEncoder().encode(Record(titles: paper.sections.map(\.title), lines: lines)) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

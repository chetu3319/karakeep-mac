import Foundation
import Testing
@testable import KarakeepKit

/// Answers when released.
private final class Writer: ExplainModel, @unchecked Sendable {
    private let lock = NSLock()
    private var _asked = 0
    private var holding = false
    private var answer: Result<[Int: String], ExplainError> = .success([0: "Sheets grow.", 1: "They shrink."])

    var asked: Int { lock.withLock { _asked } }
    func hold(_ holds: Bool) { lock.withLock { holding = holds } }
    func reply(_ answer: Result<[Int: String], ExplainError>) { lock.withLock { self.answer = answer } }

    func explain(_ request: ExplainRequest, style: ExplainStyle) async throws(ExplainError) -> Explanation { throw .failed }

    func lines(for paper: PaperText) async throws(ExplainError) -> [Int: String] {
        let answer = lock.withLock { _asked += 1; return self.answer }
        while lock.withLock({ holding }) { await Task.detached { try? await Task.sleep(for: .milliseconds(5)) }.value }
        return try answer.get()
    }
}

@Suite struct SectionLineStoreTests {
    private let folder = URL.temporaryDirectory.appending(path: "lines-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let writer = Writer()

    private func paper(_ file: String = "a file", titles: [String] = ["1 Wet", "2 Dry"]) -> SectionLineStore.Paper {
        .init(key: SectionLineStore.key(of: Data(file.utf8)),
              sections: titles.enumerated().map { PaperSection(id: $0, level: 0, title: $1, place: Destination(page: 0, x: nil, y: 0), text: 0..<1) },
              text: PaperText(title: nil, parts: titles.enumerated().map { .init(id: $0, level: 0, title: $1, text: "Words.") }))
    }

    private var files: [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }

    @Test func theyAreKeptByWhatIsInTheFile() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SectionLineStore(folder: folder)
        #expect(await store.kept(for: paper()) == nil)
        #expect(try await store.lines(for: paper(), from: writer) == [0: "Sheets grow.", 1: "They shrink."])
        // Another start of the app.
        let later = SectionLineStore(folder: folder)
        #expect(await later.kept(for: paper()) == [0: "Sheets grow.", 1: "They shrink."])
        #expect(await later.kept(for: paper("another file")) == nil)
        #expect(files.count == 1 && files.first?.lastPathComponent.hasPrefix(SectionLineStore.key(of: Data("a file".utf8))) == true)
    }

    /// As after a new version of the app that finds others.
    @Test func theyAreOnlyForTheSectionsTheyWereWrittenFor() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SectionLineStore(folder: folder)
        _ = try await store.lines(for: paper(), from: writer)
        #expect(await store.kept(for: paper(titles: ["1 Wet", "1.1 Soaked", "2 Dry"])) == nil)
    }

    @Test func aDamagedFileCountsAsNone() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SectionLineStore(folder: folder)
        _ = try await store.lines(for: paper(), from: writer)
        try Data("{\"tit".utf8).write(to: try #require(files.first))
        #expect(await store.kept(for: paper()) == nil)
    }

    @Test func askedForTwiceItIsWrittenOnce() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SectionLineStore(folder: folder)
        writer.hold(true)
        async let first = store.lines(for: paper(), from: writer)
        async let second = store.lines(for: paper(), from: writer)
        try await Task.sleep(for: .milliseconds(60))
        writer.hold(false)
        #expect(try await first == second)
        #expect(writer.asked == 1)
    }

    /// Whoever asked may have closed the paper.
    @Test func theyAreKeptThoughNobodyWaits() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SectionLineStore(folder: folder)
        writer.hold(true)
        let asking = Task { [writer, asked = paper()] in try? await store.lines(for: asked, from: writer) }
        while writer.asked == 0 { try await Task.sleep(for: .milliseconds(5)) }
        asking.cancel()
        writer.hold(false)
        for _ in 0..<200 where files.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await store.kept(for: paper()) != nil)
    }

    @Test func aFailureIsNotKept() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SectionLineStore(folder: folder)
        writer.reply(.failure(.limitReached))
        await #expect(throws: ExplainError.limitReached) { try await store.lines(for: paper(), from: writer) }
        writer.reply(.success([:]))
        await #expect(throws: ExplainError.failed) { try await store.lines(for: paper(), from: writer) }
        #expect(files.isEmpty)
        writer.reply(.success([0: "Sheets grow."]))
        #expect(try await store.lines(for: paper(), from: writer) == [0: "Sheets grow."])
    }

    /// Nothing outlives the account, not even what is still being written.
    @Test func signingOutEmptiesIt() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SectionLineStore(folder: folder)
        _ = try await store.lines(for: paper(), from: writer)
        writer.hold(true)
        let late = Task { [writer, asked = paper("another file")] in try? await store.lines(for: asked, from: writer) }
        while writer.asked < 2 { try await Task.sleep(for: .milliseconds(5)) }
        await store.empty()
        #expect(files.isEmpty)
        #expect(await store.kept(for: paper()) == nil)
        writer.hold(false)
        _ = await late.value
        #expect(files.isEmpty)
    }

    @Test func withoutAFolderNothingIsLeftBehind() async throws {
        let store = SectionLineStore(folder: nil)
        #expect(try await store.lines(for: paper(), from: writer).count == 2)
        #expect(await store.kept(for: paper()) == nil)
    }
}

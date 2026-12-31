import Foundation
import Testing
@testable import KarakeepKit

/// Another device's lines, or none, and what is saved over them.
private actor Shelf: SharedLines {
    private var kept: [Int: String]?
    private var fails = false
    private(set) var looks = 0
    private(set) var saves: [Bookmark.ID] = []
    private var answers = true
    private var holdsSaves = false

    init(_ kept: [Int: String]? = nil) { self.kept = kept }

    func put(_ lines: [Int: String]?) { kept = lines }
    func fail(_ fails: Bool) { self.fails = fails }
    func neverAnswer() { answers = false }
    func holdSaves(_ holds: Bool) { holdsSaves = holds }

    func lines(of bookmark: Bookmark.ID, key: String, titles: [String]) async -> [Int: String]? {
        looks += 1
        // Deaf to being cancelled.
        while !answers { await Task.detached { try? await Task.sleep(for: .milliseconds(5)) }.value }
        return fails ? nil : kept
    }

    func save(_ lines: [Int: String], of bookmark: Bookmark.ID, key: String, titles: [String]) async -> [Int: String]? {
        saves.append(bookmark)
        while holdsSaves, !Task.isCancelled { await Task.detached { try? await Task.sleep(for: .milliseconds(5)) }.value }
        if fails || Task.isCancelled { return nil }
        if kept == nil { kept = lines }
        return kept
    }

    var shared: [Int: String]? { kept }
}

@Suite struct SharedLineStoreTests {
    private let folder = URL.temporaryDirectory.appending(path: "shared-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let writer = Writer()
    private let gemini = [0: "Sheets grow.", 1: "They shrink."]
    private let theirs = [0: "Paper swells."]

    private func paper(_ file: String = "a file") -> SectionLineStore.Paper {
        .init(key: SectionLineStore.key(of: Data(file.utf8)),
              sections: ["1 Wet", "2 Dry"].enumerated().map { PaperSection(id: $0, level: 0, title: $1, place: Destination(page: 0, x: nil, y: 0), text: 0..<1) },
              text: PaperText(title: nil, parts: []))
    }
    private func place(_ shelf: any SharedLines, _ id: Bookmark.ID = "b") -> SharedPlace { SharedPlace(bookmark: id, lines: shelf) }
    private func until(_ done: () async -> Bool) async {
        for _ in 0..<400 where !(await done()) { try? await Task.sleep(for: .milliseconds(5)) }
    }
    /// Long enough for anything still to come to have come.
    private func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

    @Test func anotherDevicesLinesComeBeforeTheModel() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf(theirs)
        let store = SectionLineStore(folder: folder)
        #expect(try await store.lines(for: paper(), from: writer, sharing: place(shelf)) == theirs)
        #expect(writer.asked == 0)
        #expect(await store.kept(for: paper()) == theirs)
        await settle()
        #expect(await shelf.saves.isEmpty)
    }

    @Test func theModelsAreSavedForTheOthers() async throws {
        let shelf = Shelf()
        let store = SectionLineStore(folder: nil)
        #expect(try await store.lines(for: paper(), from: writer, sharing: place(shelf)) == gemini)
        await until { await shelf.shared != nil }
        #expect(await shelf.shared == gemini)
        #expect(await shelf.saves == ["b"])
    }

    /// From before there was any sharing.
    @Test func thoseKeptAreShownAndSavedOnce() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try await SectionLineStore(folder: folder).lines(for: paper(), from: writer)
        let shelf = Shelf()
        await shelf.holdSaves(true)
        let store = SectionLineStore(folder: folder)
        #expect(await store.kept(for: paper(), sharing: place(shelf)) == gemini)
        #expect(await store.kept(for: paper(), sharing: place(shelf)) == gemini)
        await shelf.holdSaves(false)
        await until { await shelf.shared != nil }
        #expect(await shelf.shared == gemini)
        await settle()
        _ = await store.kept(for: paper(), sharing: place(shelf))
        await settle()
        #expect(await shelf.saves == ["b"])
        #expect(await shelf.looks == 0)
        // Another bookmark of the same file has a file of its own.
        _ = await store.kept(for: paper(), sharing: place(shelf, "c"))
        await until { await shelf.saves.count == 2 }
        #expect(await shelf.saves == ["b", "c"])
    }

    @Test func whereAnotherDeviceWasFirstItsLinesAreKept() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try await SectionLineStore(folder: folder).lines(for: paper(), from: writer)
        let store = SectionLineStore(folder: folder)
        #expect(await store.kept(for: paper(), sharing: place(Shelf(theirs))) == gemini)
        await until { await store.kept(for: paper()) == theirs }
        #expect(await store.kept(for: paper()) == theirs)
    }

    @Test func aFailedSaveIsTriedAgainTheNextTime() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf()
        await shelf.fail(true)
        let store = SectionLineStore(folder: folder)
        #expect(try await store.lines(for: paper(), from: writer, sharing: place(shelf)) == gemini)
        await until { await shelf.saves.count == 1 }
        await settle()
        await shelf.fail(false)
        _ = await store.kept(for: paper(), sharing: place(shelf))
        await until { await shelf.shared != nil }
        #expect(await shelf.shared == gemini && writer.asked == 1)
    }

    @Test func aServerThatNeverAnswersIsNotWaitedFor() async throws {
        let shelf = Shelf(theirs)
        await shelf.neverAnswer()
        let store = SectionLineStore(folder: nil, patience: .milliseconds(80))
        let start = ContinuousClock.now
        async let first = store.lines(for: paper(), from: writer, sharing: place(shelf))
        async let second = store.lines(for: paper(), from: writer, sharing: place(shelf))
        let both = try await [first, second]
        #expect(both == [gemini, gemini])
        #expect(start.duration(to: .now) >= .milliseconds(80) && start.duration(to: .now) < .seconds(4))
        #expect(await shelf.looks == 1)
        #expect(writer.asked == 1)
    }

    @Test func theAppWaitsFiveSeconds() { #expect(SectionLineStore.patience == .seconds(5)) }

    @Test func withoutAKeyAnotherDevicesLinesStillShow() async throws {
        writer.reply(.failure(.noKey))
        let store = SectionLineStore(folder: nil)
        await #expect(throws: ExplainError.noKey) { try await store.lines(for: paper(), from: writer, sharing: place(Shelf())) }
        #expect(try await store.lines(for: paper(), from: writer, sharing: place(Shelf(theirs))) == theirs)
    }

    @Test func signedOutNothingMoreIsSaved() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf()
        let store = SectionLineStore(folder: folder)
        // While the model writes.
        writer.hold(true)
        let late = Task { [writer, paper = paper(), place = place(shelf)] in try? await store.lines(for: paper, from: writer, sharing: place) }
        await until { writer.asked == 1 }
        await store.empty()
        writer.hold(false)
        _ = await late.value
        await settle()
        #expect(await shelf.saves.isEmpty)
        // While it is being saved.
        await shelf.holdSaves(true)
        _ = try await store.lines(for: paper(), from: writer, sharing: place(shelf))
        await until { await shelf.saves.count == 1 }
        await store.empty()
        await settle()
        #expect(await shelf.shared == nil)
        #expect(await store.kept(for: paper()) == nil)
    }

    /// Nor is the model asked for one who has gone.
    @Test func signedOutWhileTheServerIsAskedTheModelIsNot() async throws {
        let shelf = Shelf()
        await shelf.neverAnswer()
        let store = SectionLineStore(folder: nil)
        let late = Task { [writer, paper = paper(), place = place(shelf)] in try? await store.lines(for: paper, from: writer, sharing: place) }
        await until { await shelf.looks == 1 }
        await store.empty()
        #expect(await late.value == nil)
        #expect(writer.asked == 0)
    }

    // MARK: Two devices

    @Test func twoDevicesShowTheSameLinesAndTheModelIsAskedOnce() async throws {
        let other = folder.appendingPathExtension("other")
        defer { [folder, other].forEach { try? FileManager.default.removeItem(at: $0) } }
        let server = FileServer()
        let mac = SectionLineStore(folder: folder), iPad = SectionLineStore(folder: other)
        let first = try await mac.lines(for: paper(), from: writer, sharing: place(KarakeepLines(client: server)))
        await until { await !server.attached.isEmpty }
        writer.reply(.success([0: "Something else."]))
        #expect(try await iPad.lines(for: paper(), from: writer, sharing: place(KarakeepLines(client: server))) == first)
        #expect(writer.asked == 1)
        #expect(await server.uploads == 1)
    }

    /// Neither found the other's, so there are two files. From the next start both show the first.
    @Test func openedOnBothAtOnceTheyComeToAgree() async throws {
        let other = folder.appendingPathExtension("other")
        defer { [folder, other].forEach { try? FileManager.default.removeItem(at: $0) } }
        let server = FileServer()
        await server.put(SharedLinesFile(pdf: paper().key, titles: ["1 Wet", "2 Dry"], lines: gemini).data(), as: "m")
        await server.put(SharedLinesFile(pdf: paper().key, titles: ["1 Wet", "2 Dry"], lines: theirs).data(), as: "i")
        for (folder, lines) in [(folder, gemini), (other, theirs)] {
            writer.reply(.success(lines))
            _ = try await SectionLineStore(folder: folder).lines(for: paper(), from: writer)
            let store = SectionLineStore(folder: folder)
            _ = await store.kept(for: paper(), sharing: place(KarakeepLines(client: server)))
            await until { await store.kept(for: paper()) == theirs }
            #expect(await store.kept(for: paper()) == theirs)
        }
        #expect(await server.calls.isEmpty)
    }
}

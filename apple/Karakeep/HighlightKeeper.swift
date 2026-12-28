import CoreGraphics
import Foundation
import KarakeepKit
import Observation

/// The highlights of one bookmark as the reader wants them, and the saving of them. What they are marked on, a PDF or a web
/// page, is the subclass's business. Writes are tasks of its own, so nothing on screen going away cancels one.
@Observable @MainActor
class HighlightKeeper {
    enum Place: Equatable {
        /// The text isn't ready.
        case unknown
        case at([PageSpan])
        case nowhere
    }

    enum Failure: Equatable {
        case create(KarakeepError)
        case edit(HighlightChange, KarakeepError)
        case delete(KarakeepError)
    }

    /// A highlight as the reader wants it, next to what the server has.
    struct Mark: Identifiable, Equatable {
        /// The server's id, or one made here until there is one. It doesn't change, so an open popover stays put.
        let id: String
        var stored: Highlight?
        var color: HighlightColor
        var note: String?
        var place = Place.unknown
        /// What to send to make it.
        var quote: Quote?
        /// A create has been tried, so it may be there even without a reply.
        var wasSent = false
        var isDeleted = false
        var failure: Failure?

        init(_ stored: Highlight) {
            id = stored.id
            self.stored = stored
            color = stored.color
            note = stored.note?.nonBlank == nil ? nil : stored.note
        }

        init(spans: [PageSpan], color: HighlightColor) {
            id = UUID().uuidString
            self.color = color
            place = .at(spans)
        }

        /// On a page that finds its own way to the text.
        init(quote: Quote, color: HighlightColor) {
            self.init(spans: [], color: color)
            self.quote = quote
        }

        var text: String? { stored?.text ?? quote?.text }
        /// Still only here.
        var isPending: Bool { stored == nil }
        /// What differs from the server.
        var change: HighlightChange {
            guard let stored else { return HighlightChange() }
            let storedNote = stored.note?.nonBlank == nil ? nil : stored.note
            return HighlightChange(color: color == stored.color ? nil : color, note: note == storedNote ? nil : .some(note))
        }
        var isUnsettled: Bool { isPending || isDeleted || failure != nil || !change.isEmpty }
    }

    let bookmarkID: Bookmark.ID
    let library: Library
    private(set) var highlightsFailure: KarakeepError?
    private var all: [Mark] = []

    /// Where the selected text is in the view, once it has settled.
    var selectionBox: CGRect?
    /// Goes up when the view should drop its selection.
    private(set) var selectionsUsed = 0

    /// The mark whose note is open, and what is typed in it.
    private(set) var openID: Mark.ID?
    var draft = ""
    private var openedDraft = ""

    @ObservationIgnored private var listing: Task<Void, Never>?
    @ObservationIgnored private var syncing: Set<Mark.ID> = []
    @ObservationIgnored private var deleted: Set<Highlight.ID> = []
    /// Counts writes, so a list asked for before one is not believed.
    @ObservationIgnored private var writes = 0

    /// The one to be brought into view as soon as its place is known.
    private(set) var soughtID: Highlight.ID?
    /// The one last looked for isn't on the page.
    private(set) var isSoughtMissing = false

    init(bookmarkID: Bookmark.ID, library: Library) {
        self.bookmarkID = bookmarkID
        self.library = library
    }

    var marks: [Mark] { all.filter { !$0.isDeleted } }
    var unplaced: [Mark] { marks.filter { $0.place == .nowhere } }
    /// Still to be looked for, those being deleted too: that may fail.
    var unknown: [Mark] { all.filter { $0.place == .unknown } }
    var failed: [Mark] { marks.filter { $0.failure != nil } }
    var openMark: Mark? { marks.first { $0.id == openID } }
    var hasUnsaved: Bool { all.contains { $0.isUnsettled } }
    var isSaving: Bool { !syncing.isEmpty }

    // MARK: Going to one

    /// Takes the reader to the highlight chosen in the list of all of them, if it is on this bookmark.
    final func takeJump() {
        guard let id = library.takeJump(in: bookmarkID) else { return }
        closeNote(save: true)
        soughtID = id
        isSoughtMissing = false
    }

    final var sought: Mark? {
        guard let soughtID else { return nil }
        return marks.first { $0.id == soughtID || $0.stored?.id == soughtID }
    }

    /// It has been brought into view, or it can't be.
    final func soughtEnded(_ id: Mark.ID, found: Bool) {
        guard sought?.id == id else { return }
        isSoughtMissing = !found
        if found { soughtID = nil }
    }

    // MARK: For the subclass

    /// There is nothing to select.
    var hasNoText: Bool { false }
    var canHighlight: Bool { false }
    /// Highlights the selection; with `note` it then opens the note.
    func highlightSelection(_ color: HighlightColor, note: Bool) {}
    /// Finds the marks whose place is unknown.
    func placeMarks() async {}
    /// What to send for a mark made without one.
    func quote(of mark: Mark) async -> Quote? { nil }

    final func highlightSelection(_ color: HighlightColor = .yellow) { highlightSelection(color, note: false) }
    final func highlightSelection(note: Bool) { highlightSelection(.yellow, note: note) }

    /// The selection has been used.
    final func dropSelection() {
        selectionBox = nil
        selectionsUsed += 1
    }

    final func add(_ mark: Mark) {
        all.append(mark)
        sync(mark.id)
    }

    final func setPlace(_ place: Place, of id: Mark.ID) { change(id) { $0.place = place } }

    /// The view is going. Anything unsaved stays, and saving carries on.
    final func stopReading() {
        closeNote(save: true)
        soughtID = nil
        isSoughtMissing = false
        listing?.cancel()
        selectionBox = nil
    }

    // MARK: The server's list

    func loadHighlights() {
        listing?.cancel()
        highlightsFailure = nil
        listing = Task {
            while !Task.isCancelled {
                let before = writes
                do throws(KarakeepError) {
                    let list = try await library.highlights(forBookmark: bookmarkID)
                    if Task.isCancelled { return }
                    if writes != before { continue }
                    merge(list)
                    await placeMarks()
                } catch {
                    if !Task.isCancelled { highlightsFailure = error }
                }
                return
            }
        }
    }

    /// The server's list, keeping what is not yet saved.
    private func merge(_ list: [Highlight]) {
        // The one being typed in keeps its identity too, or its card would go from under the reader.
        let kept = all.filter { $0.isUnsettled || syncing.contains($0.id) || $0.id == openID }
        let known = Set(kept.compactMap(\.stored?.id)).union(deleted)
        var fresh = list.filter { !known.contains($0.id) }
        var adopted: [Mark] = []
        for var mark in kept {
            // A create whose reply was lost, or is on its way, is in the list already.
            if mark.isPending, mark.wasSent, let index = fresh.firstIndex(where: { matches($0, mark.quote) }) {
                if !syncing.contains(mark.id) {
                    mark.stored = fresh[index]
                    mark.failure = nil
                }
                fresh.remove(at: index)
            }
            adopted.append(mark)
        }
        all = fresh.map { highlight in
            var mark = Mark(highlight)
            mark.place = all.first { $0.id == highlight.id }?.place ?? .unknown
            return mark
        } + adopted
        for mark in adopted { sync(mark.id) }
    }

    private func matches(_ highlight: Highlight, _ quote: Quote?) -> Bool {
        guard let quote else { return false }
        return highlight.startOffset == quote.startOffset && highlight.endOffset == quote.endOffset
            && highlight.text == quote.text
    }

    // MARK: Changes

    func setColor(_ color: HighlightColor, of id: Mark.ID) {
        change(id) { mark in
            mark.color = color
            if case .edit(var lost, let error) = mark.failure {
                lost.color = nil
                mark.failure = lost.isEmpty ? nil : .edit(lost, error)
            }
        }
        sync(id)
    }

    /// An empty note is no note.
    func setNote(_ note: String, of id: Mark.ID) {
        change(id) { mark in
            mark.note = note.nonBlank == nil ? nil : note
            if case .edit(var lost, let error) = mark.failure {
                lost.note = nil
                mark.failure = lost.isEmpty ? nil : .edit(lost, error)
            }
        }
        sync(id)
    }

    func delete(_ id: Mark.ID) {
        if openID == id { closeNote(save: false) }
        guard let mark = all.first(where: { $0.id == id }) else { return }
        // Never made, and nothing on its way.
        if mark.isPending, !syncing.contains(id) { return remove(id) }
        change(id) {
            $0.isDeleted = true
            $0.failure = nil
        }
        sync(id)
    }

    func retry(_ id: Mark.ID) {
        guard let failure = all.first(where: { $0.id == id })?.failure else { return }
        change(id) { mark in
            mark.failure = nil
            switch failure {
            case .create: break
            case .edit(let lost, _):
                if let color = lost.color { mark.color = color }
                if let note = lost.note { mark.note = note }
            case .delete: mark.isDeleted = true
            }
        }
        sync(id)
    }

    /// Gives up on what failed: an unsaved highlight goes; otherwise the server's version stands.
    func discard(_ id: Mark.ID) {
        guard let mark = all.first(where: { $0.id == id }), mark.failure != nil else { return }
        if openID == id { closeNote(save: false) }
        if mark.isPending { return remove(id) }
        change(id) { $0.failure = nil }
    }

    // MARK: The note

    func openNote(_ id: Mark.ID) {
        if openID == id { return }
        closeNote(save: true)
        guard let mark = marks.first(where: { $0.id == id }) else { return }
        openID = id
        draft = unsavedNote(of: mark) ?? mark.note ?? ""
        openedDraft = draft
    }

    /// Clicking away saves what was typed; Escape does not.
    func closeNote(save: Bool) {
        guard let id = openID else { return }
        openID = nil
        if save, draft != openedDraft { setNote(draft, of: id) }
    }

    /// Save and ⌘↩: also tries again with text that failed before.
    func saveNote() {
        guard let id = openID else { return }
        closeNote(save: false)
        setNote(draft, of: id)
    }

    /// What a card shows: the note, or the one that wasn't saved.
    func cardNote(of mark: Mark) -> String? { unsavedNote(of: mark) ?? mark.note }

    private func unsavedNote(of mark: Mark) -> String? {
        guard case .edit(let lost, _) = mark.failure, let note = lost.note else { return nil }
        return note ?? ""
    }

    // MARK: Saving

    private func change(_ id: Mark.ID, _ edit: (inout Mark) -> Void) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        edit(&all[index])
    }

    private func remove(_ id: Mark.ID) { all.removeAll { $0.id == id } }

    /// One request at a time for each mark, until the server has what the reader wants or it fails. Whatever changes
    /// meanwhile is sent next, so replies can't cross.
    private func sync(_ id: Mark.ID) {
        guard syncing.insert(id).inserted else { return }
        Task {
            while await step(id) {}
            syncing.remove(id)
        }
    }

    /// False when there is nothing left to send.
    private func step(_ id: Mark.ID) async -> Bool {
        guard let mark = all.first(where: { $0.id == id }) else { return false }
        if mark.isPending { return await create(mark) }
        guard let stored = mark.stored else { return false }
        if mark.isDeleted {
            do throws(KarakeepError) {
                try await library.deleteHighlight(id: stored.id)
                writes += 1
                deleted.insert(stored.id)
                remove(id)
            } catch {
                change(id) {
                    $0.isDeleted = false
                    $0.failure = .delete(error)
                }
            }
            return true
        }
        let sent = mark.change
        guard !sent.isEmpty else { return false }
        do throws(KarakeepError) {
            let saved = try await library.updateHighlight(id: stored.id, sent)
            writes += 1
            change(id) { settle(&$0, sent, saved) }
        } catch {
            change(id) { revert(&$0, sent, error) }
        }
        return true
    }

    private func create(_ mark: Mark) async -> Bool {
        let id = mark.id
        if case .create = mark.failure { return false }
        var quote = mark.quote
        if quote == nil {
            quote = await self.quote(of: mark)
            change(id) { $0.quote = quote }
        }
        guard let quote else {
            remove(id)
            return false
        }
        // The reader may have changed it while the text was being read.
        guard let mark = all.first(where: { $0.id == id }) else { return false }
        if mark.isDeleted, !mark.wasSent {
            remove(id)
            return false
        }
        do throws(KarakeepError) {
            if mark.wasSent {
                let claimed = Set(all.compactMap(\.stored?.id))
                let list = try await library.highlights(forBookmark: bookmarkID)
                if let found = list.first(where: { !claimed.contains($0.id) && matches($0, quote) }) {
                    change(id) { $0.stored = found }
                    return true
                }
            }
            change(id) { $0.wasSent = true }
            let new = NewHighlight(bookmarkId: bookmarkID, startOffset: quote.startOffset, endOffset: quote.endOffset,
                                   color: mark.color, text: quote.text, note: mark.note,
                                   prefix: quote.prefix, suffix: quote.suffix)
            let saved = try await library.createHighlight(new)
            writes += 1
            change(id) {
                $0.stored = saved
                settle(&$0, HighlightChange(color: new.color, note: .some(new.note)), saved)
            }
        } catch {
            guard all.first(where: { $0.id == id })?.isDeleted == false else {
                remove(id)
                return false
            }
            change(id) { $0.failure = .create(error) }
            return false
        }
        return true
    }

    /// Takes the server's word for what was sent, unless it has been changed again since. A server that tidies a value must
    /// not be sent it for ever.
    private func settle(_ mark: inout Mark, _ sent: HighlightChange, _ saved: Highlight) {
        mark.stored = saved
        if let color = sent.color, mark.color == color { mark.color = saved.color }
        if let note = sent.note, mark.note == note { mark.note = saved.note?.nonBlank == nil ? nil : saved.note }
    }

    /// Puts the server's state back on screen, keeping what was lost to try again.
    private func revert(_ mark: inout Mark, _ sent: HighlightChange, _ error: KarakeepError) {
        guard let stored = mark.stored else { return }
        var lost = HighlightChange()
        if case .edit(let earlier, _) = mark.failure { lost = earlier }
        if let color = sent.color, mark.color == color {
            mark.color = stored.color
            lost.color = color
        }
        if let note = sent.note, mark.note == note {
            mark.note = stored.note?.nonBlank == nil ? nil : stored.note
            lost.note = note
        }
        if !lost.isEmpty { mark.failure = .edit(lost, error) }
    }
}

// Tries Gemini on the sections of real papers with the app's own request, and prints its lines as Markdown. It sends the papers' text
// to Google, so use published papers only. What came of it is in docs/superpowers/plans/2026-12-31-contents-samples.md.
//
// `scripts/contents-sections.sh --lines FILE…` does it. The key is read from the Keychain item "karakeep-gemini-test" and is never
// printed:
//   security add-generic-password -a "$USER" -s karakeep-gemini-test -w

import KarakeepKit
import PDFKit

/// Counts what each request took. The app has no use for that.
private final class Counter: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var used: [(sent: Int, thought: Int, answered: Int)] = []
    private var asking: URLSessionDataTask?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var plain = request
        if let stream = request.httpBodyStream {
            stream.open()
            var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
            stream.close()
            plain.httpBodyStream = nil
            plain.httpBody = data
        }
        asking = GeminiExplainModel.quietSession.dataTask(with: plain) { [weak self] data, response, error in
            guard let self else { return }
            if let error { client?.urlProtocol(self, didFailWithError: error); return }
            if let data, let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let use = reply["usageMetadata"] as? [String: Any] {
                Self.lock.withLock {
                    Self.used.append((use["promptTokenCount"] as? Int ?? 0, use["thoughtsTokenCount"] as? Int ?? 0, use["candidatesTokenCount"] as? Int ?? 0))
                }
            }
            if let code = (response as? HTTPURLResponse)?.statusCode, code != 200, let data {
                FileHandle.standardError.write(Data("HTTP \(code): \(String(decoding: data.prefix(400), as: UTF8.self))\n".utf8))
            }
            client?.urlProtocol(self, didReceive: response!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data ?? Data())
            client?.urlProtocolDidFinishLoading(self)
        }
        asking?.resume()
    }

    override func stopLoading() { asking?.cancel() }
}

@main struct Try {
    static func main() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Counter.self]
        configuration.timeoutIntervalForRequest = 200
        let key = key(), session = URLSession(configuration: configuration)
        // One after another, so that each is timed and counted by itself.
        for path in CommandLine.arguments.dropFirst() where !path.hasPrefix("--") {
            guard let document = PDFDocument(url: URL(fileURLWithPath: path)) else { print("can't read \(path)"); continue }
            let text = PDFText(pages: (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" })
            let sections = PDFOutlineReader.sections(of: document, text: text)
            let title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
            let paper = PaperText(title: title, sections: sections, of: text)
            let start = Date.now
            var lines: [Int: String] = [:], failure = ""
            do { lines = try await GeminiExplainModel(key: { key }, session: session).lines(for: paper) } catch { failure = "FAILED: \(error)" }
            let seconds = Date.now.timeIntervalSince(start)
            let used = Counter.lock.withLock { defer { Counter.used = [] }; return Counter.used.last ?? (0, 0, 0) }
            print("""
                ### \((path as NSString).lastPathComponent)

                \(document.pageCount) pages, \(paper.parts.count) sections asked for, \(lines.count) lines. \(String(format: "%.1f", seconds)) s; \
                tokens: \(used.sent) sent, \(used.thought) thought, \(used.answered) answered. \(failure)

                """)
            for section in sections {
                let line = lines[section.id].map { "\($0) (\($0.split(separator: " ").count))" }
                    ?? (paper.parts.contains { $0.id == section.id } ? "**LEFT OUT**" : "–")
                print("\(section.level == 0 ? "" : "  ")- **\(section.title)** \(line)")
            }
            print()
        }
    }

    static func key() -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", "karakeep-gemini-test", "-w"]
        process.standardOutput = pipe
        try! process.run()
        return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// Tries Gemini on citations in real papers with the app's own request, and prints what it says as Markdown. It sends the sentences
// around each to Google, so use published papers only. What came of it is in docs/superpowers/plans/2026-12-29-citations-samples.md.
//
//   K=KarakeepKit/Sources/KarakeepKit
//   swiftc -swift-version 6 -parse-as-library -o /tmp/cite-try scripts/cite-try.swift $K/Explain/*.swift && /tmp/cite-try FOLDER [from-to]
//
// FOLDER holds the PDFs, named by arXiv number (curl -sLo 1706.03762.pdf https://arxiv.org/pdf/1706.03762). The key is read
// from the Keychain item "karakeep-gemini-test" and is never printed:
//   security add-generic-password -a "$USER" -s karakeep-gemini-test -w

import AppKit
import PDFKit

struct Sample {
    let paper, title: String
    let page: Int
    /// Words of the page that end with the citation, and the citation.
    let at, words: String
    let reference: String
}

let samples = [
    // What the instructions were written on.
    Sample(paper: "1706.03762", title: "Attention Is All You Need", page: 2, at: "factorization tricks [21]", words: "[21]",
           reference: "[21] Oleksii Kuchaiev and Boris Ginsburg. Factorization tricks for LSTM networks. arXiv preprint arXiv:1703.10722, 2017."),
    Sample(paper: "1810.04805", title: "BERT: Pre-training of Deep Bidirectional Transformers for Language Understanding", page: 2, at: "like Radford et al. (2018)", words: "Radford et al. (2018)",
           reference: "Alec Radford, Karthik Narasimhan, Tim Salimans, and Ilya Sutskever. 2018. Improving language understanding with unsupervised learning. Technical report, OpenAI."),
    Sample(paper: "1512.03385", title: "Deep Residual Learning for Image Recognition", page: 2, at: "experiments on ImageNet [36]", words: "[36]",
           reference: "[36] O. Russakovsky, J. Deng, H. Su, J. Krause, S. Satheesh, S. Ma, Z. Huang, A. Karpathy, A. Khosla, M. Bernstein, et al. Imagenet large scale visual recognition challenge. arXiv:1409.0575, 2014."),
    Sample(paper: "2006.11239", title: "Denoising Diffusion Probabilistic Models", page: 5, at: "BigGAN [3]", words: "[3]",
           reference: "[3] Andrew Brock, Jeff Donahue, and Karen Simonyan. Large scale GAN training for high fidelity natural image synthesis. In International Conference on Learning Representations, 2019."),
    Sample(paper: "2202.13477", title: "Superspreading and Heterogeneity in Epidemics", page: 2, at: "pioneers in the field [2]", words: "[2]",
           reference: "[2] H. Heesterbeek. The law of mass-action in epidemiology: A historical perspective. In K. Cuddington and B. E. Beisner, editors, Ecological Paradigms Lost, Theor. Ecol. Ser., pages 81–105. Academic Press, Burlington, 2005."),
    // Chosen once the instructions were settled.
    Sample(paper: "1609.02907", title: "Semi-Supervised Classification with Graph Convolutional Networks", page: 2, at: "suggested in Hammond et al. (2011)", words: "Hammond et al. (2011)",
           reference: "David K. Hammond, Pierre Vandergheynst, and R´emi Gribonval. Wavelets on graphs via spectral graph theory. Applied and Computational Harmonic Analysis, 30(2):129–150, 2011."),
    Sample(paper: "2010.11929", title: "An Image is Worth 16x16 Words: Transformers for Image Recognition at Scale", page: 2, at: "BERT (Devlin et al., 2019)", words: "Devlin et al., 2019",
           reference: "Jacob Devlin, Ming-Wei Chang, Kenton Lee, and Kristina Toutanova. BERT: Pre-training of deep bidirectional transformers for language understanding. In NAACL, 2019."),
    Sample(paper: "2103.00020", title: "Learning Transferable Visual Models From Natural Language Supervision", page: 2, at: "VirTex (Desai & Johnson, 2020)", words: "Desai & Johnson, 2020",
           reference: "Desai, K. and Johnson, J. Virtex: Learning visual representations from textual annotations. arXiv preprint arXiv:2006.06666, 2020."),
    Sample(paper: "2005.14165", title: "Language Models are Few-Shot Learners", page: 3, at: "For instance [HLW+20]", words: "[HLW+20]",
           reference: "[HLW+20] Dan Hendrycks, Xiaoyuan Liu, Eric Wallace, Adam Dziedzic, Rishabh Krishnan, and Dawn Song. Pretrained transformers improve out of distribution robustness. arXiv preprint arXiv:2004.06100, 2020."),
    Sample(paper: "2612.37441", title: "Beyond the Price at the Pump: Energy News and Inflation Expectations", page: 2, at: "household inflation expectations between 2009 and 2011. Binder (2018)", words: "Binder (2018)",
           reference: "Binder, Carola Conces (2018). “Inflation Expectations and the Price at the Pump,” Journal of Macroeconomics 58, 1-18."),
    Sample(paper: "2203.15556", title: "Training Compute-Optimal Large Language Models", page: 2, at: "than that of Kaplan et al. (2020)", words: "Kaplan et al. (2020)",
           reference: "J. Kaplan, S. McCandlish, T. Henighan, T. B. Brown, B. Chess, R. Child, S. Gray, A. Radford, J. Wu, and D. Amodei. Scaling laws for neural language models. arXiv preprint arXiv:2001.08361, 2020."),
    Sample(paper: "1905.11946", title: "EfficientNet: Rethinking Model Scaling for Convolutional Neural Networks", page: 2, at: "empirical results (Zagoruyko & Komodakis, 2016)", words: "Zagoruyko & Komodakis, 2016",
           reference: "Zagoruyko, S. and Komodakis, N. Wide residual networks. BMVC, 2016."),
    Sample(paper: "1901.08149", title: "TransferTransfo: A Transfer Learning Approach for Neural Network Based Conversational Agents", page: 3, at: "inputs (Radford et al., 2018; Devlin et al., 2018)", words: "Devlin et al., 2018",
           reference: "Devlin, J.; Chang, M.-W.; Lee, K.; and Toutanova, K. 2018. BERT: Pre-training of Deep Bidirectional Transformers for Language Understanding. arXiv:1810.04805 [cs]. arXiv: 1810.04805."),
    Sample(paper: "2202.13477", title: "Superspreading and Heterogeneity in Epidemics", page: 2, at: "contagious pathogen carrier [3]", words: "[3]",
           reference: "[3] J. O. Lloyd-Smith et al. Superspreading and the eﬀect of individual variation on disease emergence. Nature, 438:355–359, 2005."),
    Sample(paper: "1706.03762", title: "Attention Is All You Need", page: 2, at: "long short-term memory [13]", words: "[13]",
           reference: "[13] Sepp Hochreiter and Jürgen Schmidhuber. Long short-term memory. Neural computation, 9(8):1735–1780, 1997."),
]

@main struct Try {
    static func main() async {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let key = key()
        let model = GeminiExplainModel(key: { key })
        var chosen = Array(samples.enumerated())
        if let range = CommandLine.arguments.dropFirst(2).first?.split(separator: "-").compactMap({ Int($0) }), range.count == 2 {
            chosen = chosen.filter { ($0.offset + 1) >= range[0] && ($0.offset + 1) <= range[1] }
        }
        // All at once: each is a few seconds.
        let lines = await withTaskGroup(of: (Int, String).self) { group in
            for (index, sample) in chosen {
                group.addTask { (index, await answer(sample, index, folder, model)) }
            }
            var lines: [(Int, String)] = []
            for await line in group { lines.append(line) }
            return lines
        }
        for (_, line) in lines.sorted(by: { $0.0 < $1.0 }) { print(line) }
    }

    static func answer(_ sample: Sample, _ index: Int, _ folder: URL, _ model: GeminiExplainModel) async -> String {
        guard let page = PDFDocument(url: folder.appending(path: "\(sample.paper).pdf"))?.page(at: sample.page - 1), let text = page.string,
              let place = text.range(of: anySpace(sample.at), options: .regularExpression),
              let words = text.range(of: anySpace(sample.words), options: [.regularExpression, .backwards], range: place) else {
            return "## \(index + 1). \(sample.paper): NOT FOUND in the page\n"
        }
        let request = CitationRequest(title: sample.title, before: String(text[..<words.lowerBound].suffix(1500)), words: sample.words,
                                      after: String(text[words.upperBound...].prefix(1000)), reference: sample.reference)
        let start = Date.now
        let said: String
        do { said = try await model.reason(for: request) ?? "(nothing)" } catch { said = "FAILED: \(error)" }
        let sent = CitationPrompt(request).text.components(separatedBy: "\n\n").first { $0.hasPrefix("TEXT") } ?? ""
        return """
            ## \(index + 1). \(sample.title), page \(sample.page)

            > \(sent.dropFirst(6))

            \(sample.reference)

            **\(said)** (\(said.split(separator: " ").count) words, \(String(format: "%.1f", Date.now.timeIntervalSince(start))) s)

            """
    }

    /// Lines may end anywhere in it.
    static func anySpace(_ words: String) -> String {
        words.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+")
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

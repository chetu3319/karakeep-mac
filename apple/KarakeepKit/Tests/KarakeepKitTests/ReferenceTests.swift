import Foundation
import Testing
@testable import KarakeepKit

@Suite struct ReferenceTests {
    @Test(arguments: [
        ("Jimmy Lei Ba. Layer normalization. arXiv preprint arXiv:1607.06450, 2016.", "1607.06450"),
        ("N. Kalchbrenner. Linear time. arXiv preprint arXiv:1610.10099v2, 2017.", "1610.10099"),
        ("Junyoung Chung. Empirical evaluation. CoRR, abs/1412.3555, 2014.", "1412.3555"),
        ("J. Rae. Insights from training Gopher. arXiv 2112.11446, 2021.", "2112.11446"),
        ("D. Klein. Unified models, 2022. URL https://arxiv.org/abs/2202.01169.", "2202.01169"),
        ("A. Kitaev. Topological computation. arXiv:1607. 06450.", "1607.06450"),
        ("Kitaev, A. 2016, Phys. Rev., arXiv: 1607.06450", "1607.06450"),
        ("A. Author. Title. doi:10.48550/arXiv.1607.06450", "1607.06450"),
        ("Hinshaw, G., Maps. 2003, ApJS, 148, 1, arXiv:astro-ph/0302207", "astro-ph/0302207"),
        // The hyphen went with the end of a line.
        ("Lewis, A., Parameters. 2002, Phys. Rev., arXiv:astroph/0205436", "astro-ph/0205436"),
        ("Clauset, A., 2006, Preprint math.ST/0609163.", "math/0609163"),
        ("P. Nason, HERWIG 6.5, hep-ph/0405247.", "hep-ph/0405247"),
    ])
    func findsAnArxivNumber(text: String, number: String) { #expect(Reference(text).arxiv?.name == number) }

    @Test(arguments: [
        "Ada One. First. Journal 12, pages 1607.06450, 2016.",
        "Ada One. First. arXiv preprint, 2016.",
        "Ada One. First. arXiv:1699.06450.",
        "Ada One. First. https://example.com/abs/x",
    ])
    func findsNoneWhereThereIsNone(text: String) { #expect(Reference(text).arxiv == nil) }

    @Test(arguments: [
        ("P. Virtanen. SciPy 1.0. 2020. doi: 10.1038/s41592-019-0686-2.", "10.1038/s41592-019-0686-2"),
        ("C. Harris. NumPy. 2020. doi: 10.1038/ s41586-020-2649-2.", "10.1038/s41586-020-2649-2"),
        ("N. Jouppi. TPU. URL https://doi.org/10.1145/3079856.3080246.", "10.1145/3079856.3080246"),
        ("A. One. First (doi:10.1016/S0140-6736(20)30183-5).", "10.1016/S0140-6736(20)30183-5"),
        ("A. One. First [10.1000/xyz123], 2001.", "10.1000/xyz123"),
    ])
    func findsADOI(text: String, doi: String) { #expect(Reference(text).doi == doi) }

    @Test func aDOIOfArxivIsAnArxivNumberOnly() {
        #expect(Reference("A. Author. Title. doi:10.48550/arXiv.1607.06450").doi == nil)
        #expect(Reference("A. Author. Title. 2010, pages 10.1038").doi == nil)
    }

    @Test(arguments: [
        ("Ada One. First. Journal, 9(8):1735–1780, 1997.", 1997),
        ("Alan Akbik. 2018. Contextual embeddings. In COLING, pages 1638–1649.", 2018),
        ("Manning, A. (2003a). Monopsony in Motion. Princeton University Press.", 2003),
        ("Frings, H. (2020). The FDZ Panel 1976-2014. Methodenreport.", 2020),
        ("Efstathiou, G., Hybrid estimation. 2006, MNRAS, 370, 343, arXiv:1901.01107", 2006),
    ])
    func findsTheYear(text: String, year: Int) { #expect(Reference(text).year == year) }

    @Test func hasNoYearWhereNoneIsPrinted() {
        #expect(Reference("Ada One. First. In press. arXiv:1901.01107").year == nil)
    }

    @Test(arguments: [
        ("[2] Dzmitry Bahdanau, Kyunghyun Cho, and Yoshua Bengio. Neural machine translation by jointly learning to align and translate. CoRR, abs/1409.0473, 2014.",
         "Neural machine translation by jointly learning to align and translate"),
        ("[16] Łukasz Kaiser and Samy Bengio. Can active memory replace attention? In Advances in Neural Information Processing Systems, 2016.",
         "Can active memory replace attention?"),
        ("[15] S. Hochreiter and J. Schmidhuber. Long short-term memory. Neural computation, 9(8):1735–1780, 1997.", "Long short-term memory"),
        ("[3] W. L. Briggs, S. F. McCormick, et al. A Multigrid Tutorial. Siam, 2000.", "A Multigrid Tutorial"),
        ("[13] K. C. Earhart et al. Outbreak of influenza in highly vaccinated crew of U.S. Navy ship. Emerg. Infect. Dis., 7(3), 2001.",
         "Outbreak of influenza in highly vaccinated crew of U.S. Navy ship"),
        ("Yacine Jernite, Samuel R. Bowman, and David Sontag. 2017. Discourse-based objectives for fast learning. CoRR, abs/1705.00557.",
         "Discourse-based objectives for fast learning"),
        ("Szegedy, C., Liu, W., Jia, Y., and Rabinovich, A. Going deeper with convolutions. CVPR, pp. 1–9, 2015.", "Going deeper with convolutions"),
        ("Zoph, B. and Le, Q. V. Neural architecture search with reinforcement learning. ICLR, 2017.",
         "Neural architecture search with reinforcement learning"),
        ("Devlin, J.; Chang, M.-W.; and Toutanova, K. 2018. BERT: Pre-training of Deep Transformers. arXiv:1810.04805 [cs].",
         "BERT: Pre-training of Deep Transformers"),
        ("Bossler, M. and Gerner, H.-D. (2020). Employment Effects of the New Minimum Wage: Evidence. Industrial Review 73 (5), pp. 1070–1094.",
         "Employment Effects of the New Minimum Wage: Evidence"),
        ("Carroll, Christopher D. (2003). “Macroeconomic Expectations of Households,” Quarterly Journal of Economics 118(1), 269-298.",
         "Macroeconomic Expectations of Households"),
        ("[34] R. L. Crole, Categories for Types, Cambridge U. Press, Cambridge, 1993.", "Categories for Types"),
        ("[56] A. Joyal and R. Street, Braided monoidal categories, Macquarie Math Reports 860081 (1986).", "Braided monoidal categories"),
        ("Bennett, C. L., Halpern, M., Hinshaw, G., et al., First-Year Maps and Basic Results. 2003, ApJS, 148, 1", "First-Year Maps and Basic Results"),
        ("[7] R. Girshick. Fast R-CNN. In ICCV, 2015.", "Fast R-CNN"),
        ("[36] P. Cvitanovic, Group Theory, Princeton U. Press, Princeton, 2003. Available at http://www.nbi.dk/GroupTheory/.", "Group Theory"),
        ("Williams, Ronald J. Simple statistical algorithms. Machine learning, 8(3-4):229–256, 1992.", "Simple statistical algorithms"),
        ("Hinton, Geoffrey E., Krizhevsky, Alex, and Wang, Sida D. Transforming auto-encoders. In ICANN, 2011.", "Transforming auto-encoders"),
        ("Lewis, A. & Bridle, S., Cosmological parameters from CMB. 2002, Phys. Rev., D66, 103511", "Cosmological parameters from CMB"),
    ])
    func guessesTheTitle(text: String, title: String) { #expect(Reference(text).title == title) }

    @Test func guessesNoTitleWhereNoneIsPrinted() {
        #expect(Reference("[60] S. Frixione and B. R. Webber, JHEP 0206 (2002) 029.").title == nil)
        #expect(Reference("Somebody").title == nil)
    }

    // MARK: Whether a paper is the one meant

    private let reference = Reference("[15] S. Hochreiter and J. Schmidhuber. Long short-term mem- ory for eﬃcient nets. Neural computation, 9(8):1735–1780, 1997.")

    @Test func theTitleHasToBeThere() {
        #expect(reference.prints(title: "Long Short-Term Memory for Efficient Nets", year: 1997, authors: ["S. Hochreiter"]))
        #expect(!reference.prints(title: "Long Short-Term Memory for Speech", year: 1997, authors: ["S. Hochreiter"]))
        // Part of a longer title is another paper.
        #expect(!reference.prints(title: "Long Short-Term Memory", year: 1997, authors: ["S. Hochreiter"]))
        #expect(!reference.prints(title: "Memory for efficient nets", year: 1997, authors: ["S. Hochreiter"]))
        #expect(!Reference("A. One. Deep learning: a survey. 2015.").prints(title: "Deep learning", year: 2015, authors: ["A. One"]))
        #expect(!reference.prints(title: "", year: 1997, authors: ["S. Hochreiter"]))
    }

    @Test func theYearMayBeOneApart() {
        let title = "Long short-term memory for efficient nets"
        for (year, isIt) in [(1995, false), (1996, true), (1998, true), (1999, false)] {
            #expect(reference.prints(title: title, year: year, authors: ["S. Hochreiter"]) == isIt)
        }
        #expect(reference.prints(title: title, year: nil, authors: ["S. Hochreiter"]))
    }

    @Test func theFirstAuthorHasToBeThereToo() {
        // A book, and an article of the same title a year earlier.
        let book = Reference("[34] B. D. Ripley. Pattern recognition and neural networks. Cambridge university press, 1996.")
        let title = "Pattern Recognition and Neural Networks"
        #expect(!book.prints(title: title, year: 1995, authors: ["Yann LeCun", "Yoshua Bengio"]))
        #expect(book.prints(title: title, year: 1996, authors: ["Brian D. Ripley", "N. Hjort"]))
        #expect(!book.prints(title: title, year: 1996, authors: ["N. Hjort", "Brian D. Ripley"]))
        #expect(!book.prints(title: title, year: 1996, authors: []))
        // Before the title, not in it or after it.
        #expect(!Reference("A. One. The life of Bayes. In B. Two, editor, Lives, 1999.").prints(title: "The life of Bayes", year: 1999, authors: ["T. Bayes"]))
        #expect(!Reference("A. One. The life of Bayes. In B. Two, editor, Lives, 1999.").prints(title: "The life of Bayes", year: 1999, authors: ["B. Two"]))
    }

    @Test(arguments: [
        ("O. T¨ackstr¨om. A model. 2016.", "Oscar Täckström"),
        ("Łukasz Kaiser. A model. 2016.", "Lukasz Kaiser"),
        ("J. Søgaard. A model. 2016.", "Jan Sogaard"),
        ("T. San- dler. A model. 2016.", "Tuomas Sandler"),
        ("Erik F Tjong Kim Sang. A model. 2016.", "E. F. Tjong-Kim-Sang"),
        ("A. Kirillov, Jr. A model. 2016.", "Alexander Kirillov Jr."),
        ("van der Maaten, L. A model. 2016.", "L. van der Maaten"),
    ])
    func namesArePrintedInManyWays(text: String, author: String) {
        #expect(Reference(text).prints(title: "A model", year: 2016, authors: [author]))
    }

    @Test func aNumberMayBeMisprinted() {
        #expect(reference.names(title: "Something else", authors: ["Jürgen Schmidhuber"]))
        #expect(reference.names(title: "Long short-term memory for efficient nets", authors: []))
        #expect(!reference.names(title: "Something else", authors: ["Ada One"]))
    }
}

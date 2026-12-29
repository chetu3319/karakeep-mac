# Citation cards on real papers

Tried on published papers from arXiv, 2026-12-29.

## 1. From a link to its reference

The app's own code went through every link of a paper. "Right" means that the reference has the number, or the first author and year, that the link shows. Where the link shows neither (as "PCP13"), I read the reference.

| Paper | Kind | Citation links | Right | Wrong | No card |
|---|---|---|---|---|---|
| Attention Is All You Need, 1706.03762 | numbers, one column | 76 | 76 | 0 | 0 |
| Deep Residual Learning, 1512.03385 | numbers, two columns | 177 | 177 | 0 | 0 |
| BERT, 1810.04805 | authors and years, two columns | 209 | 209 | 0 | 0 |
| Planck 2015 results XIII, 1502.01589 | astronomy, 357 references cited | 1344 | 1344 | 0 | 0 |
| EfficientNet, 1905.11946 | links that tell only a height, in two columns | 285 | 273 | 0 | 12 |

None of the 554 references of these five has any of the next one in it, and none is cut short. The 12 without a card are all of one reference, level with a table in the other column; a click on them jumps there, as today.

The same code on 30 more papers: 22 have links that it reads, and 3,862 of those open a card. I found no reference there that runs into the next. The odd cases:

- *Power-law distributions* (0706.1062): one link without words of its own opens only the end of a reference ("2nd edition."). The links in that file lead a line or more beside their references; the number in the link puts the others right.
- *Observation of a new particle*, ATLAS (1207.7214): 20 links have no words of their own, and still open a reference.
- No cards in 8, whose files have no citation links that can be told. Among them are GANs (1406.2661), Adam (1412.6980) and the LIGO discovery (1602.03837), whose list has no heading.

# Sections found in published papers

What `scripts/contents-sections.sh` found in 35 papers from arXiv: computer science, physics, mathematics, statistics, biology, medicine,
economics, sociology, climate. The rules were written while looking at these same papers, so a new one can still surprise.

**Wrong entries: none in 35.** The plan asked for none in 19 of 20. Two papers have no list and so get no Contents button.

## With an outline in the file (18)

The outline is used in all 18: 407 entries, each leading to its own printed title. Mathematics is often lost in an outline ("base CDM
cosmology"), so there the title is told as it is printed, where the page has more of it.

These 18 also check the second way. With the outline taken out, the headings alone gave:

| Paper | Outline | Found again | Missed |
| --- | --- | --- | --- |
| 0903.0340, 1207.7214, 1301.3781, 1609.02907, 1706.03762, 2001.08361, 2005.14165, 2006.11239, 2111.13692, 2203.15556, 2612.37441 | 262 | 261 | the second References of 2111.13692 |
| 1312.6114, 1503.02531, 2010.11929 | 64 | 60 | parts that stand alone under a section, left out on purpose |
| 1502.01589 | 28 | 24 | the parts of section 3 |
| 1901.08149 | 8 | 6 | two parts without numbers |
| 2004.03934 | 30 | 20 | the appendices and references |
| 2202.13477 | 15 | 0 | a book chapter, numbered "23.1": no list |

They also found 64 that the outlines leave out, all of them real: abstracts, references, acknowledgements, and the parts of 2001.08361.
None was wrong.

## Without an outline (17)

| Paper | Sections | Missed or odd |
| --- | --- | --- |
| 0706.1062 | – | Titles run into the first line of the text. No list. |
| 1011.1669 | 9 | |
| 1406.2661 | 12 | |
| 1412.6980 | 18 | |
| 1512.03385 | 16 | |
| 1602.03837 | 11 | The journal prints no title over its references. |
| 1605.06086 | – | Titles without numbers, no larger than the text. No list. Its outline holds only "References". |
| 1703.03400 | 23 | |
| 1810.04805 | 26 | |
| 1905.11946 | 17 | |
| 2103.00020 | 38 | |
| 2107.03374 | 49 | |
| 2108.13356 | 7 | Parts under a section, which have no numbers. |
| 2202.07171 | 8 | The same. |
| 2212.04474 | 33 | |
| 2304.02873 | 11 | "Figure legend" is one of its sections. |
| 9805201 | 27 | |

It takes 0.07 to 0.4 seconds with an outline, and 0.1 to 1.2 without (48 pages took the longest), off the main thread.

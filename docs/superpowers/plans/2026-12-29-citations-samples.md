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

## 2. From a reference to the paper

Looked up for real on 2026-12-29.

| References | Right | Wrong | Not found |
|---|---|---|---|
| First 20, four from each of the five papers | 18 | 1 | 1 |
| The same 20 after the fix | 18 | 0 | 2 |
| 20 new ones, four from each of five other papers, chosen before looking | 12 | 0 | 8 |

- **The wrong one:** B. D. Ripley, *Pattern recognition and neural networks*, a book of 1996, was taken for an article of the same title by LeCun, Bengio and others, 1995. The whole title is printed and the years are one apart, so it passed. Since then the first author's family name has to be printed before the title as well; it is now not found.
- **Not found in the same 20:** Ripley's book, and LeCun and others, *Efficient backprop*, 1998.
- **Not found in the new 20** (from 1703.03400, 0903.0340, 2612.37441, 2202.13477 and 2103.00020): Bengio, *On the optimization of a synaptic learning rule*; Curry and Feys, *Combinatory Logic*; Kaiser, *Drawing Theories Apart*, whose words run together in the PDF; Ambler's thesis; Desmet; Hamilton, *Vector Autoregressions*, where the service offers another author's; and Andre, *Narratives about the Macroeconomy*, and Bybee, *Business News and Business Cycles*, which the service dates more than a year before the reference does.
- Old books, theses and economics papers are the ones missed. All of them still show their printed reference and Show in references.
- Semantic Scholar refused 5 of the new 20 through all three tries. Asked again a little later, 4 were right and 1 not found. In the app such a card says "Can't look this paper up right now." with Try again.
- arXiv took up to 10 seconds for a reference with an arXiv number.

## 3. Why it's cited here

Gemini 3.8 Flash with the app's own request (`apple/scripts/cite-try.swift`). The instructions were written on the first five; the other ten were chosen when they were settled. I read each against the sentences sent.

- **10 of the 10 are true, and none is made up.** Longest: 24 words. The weakest is 13, where "showing that" is a little more than "as it is commonly done".
- 1.3 to 3.0 seconds each for the ten.
- About 610 tokens sent and 25 received for each (measured on three).

### 1. Attention Is All You Need, page 2

> Aligning the positions to steps in computation time, they generate a sequence of hidden states ht, as a function of the previous hidden state ht−1 and the input for position t. This inherently sequential nature precludes parallelization within training examples, which becomes critical at longer sequence lengths, as memory constraints limit batching across examples. Recent work has achieved significant improvements in computational efficiency through factorization tricks ⟦[21]⟧ and conditional computation [32], while also improving model performance in case of the latter. The fundamental constraint of sequential computation, however, remains.

[21] Oleksii Kuchaiev and Boris Ginsburg. Factorization tricks for LSTM networks. arXiv preprint arXiv:1703.10722, 2017.

**Cited as an example of recent work using factorization tricks to significantly improve computational efficiency.** (15 words, 1.4 s)

### 2. BERT: Pre-training of Deep Bidirectional Transformers for Language Understanding, page 2

> In addition to the masked language model, we also use a “next sentence prediction” task that jointly pretrains text-pair representations. The contributions of our paper are as follows: • We demonstrate the importance of bidirectional pre-training for language representations. Unlike ⟦Radford et al. (2018)⟧, which uses unidirectional language models for pre-training, BERT uses masked language models to enable pretrained deep bidirectional representations. This is also in contrast to Peters et al. (2018a), which uses a shallow concatenation of independently trained left-to-right and right-to-left LMs. • We show that pre-trained representations reduce the need for many heavily-engineered taskspecific architectures.

Alec Radford, Karthik Narasimhan, Tim Salimans, and Ilya Sutskever. 2018. Improving language understanding with unsupervised learning. Technical report, OpenAI.

**Contrasted with the proposed method as an approach that uses unidirectional language models for pre-training.** (15 words, 1.4 s)

### 3. Deep Residual Learning for Image Recognition, page 2

> Identity shortcut connections add neither extra parameter nor computational complexity. The entire network can still be trained end-to-end by SGD with backpropagation, and can be easily implemented using common libraries (e.g., Caffe [19]) without modifying the solvers. We present comprehensive experiments on ImageNet ⟦[36]⟧ to show the degradation problem and evaluate our method. We show that: 1) Our extremely deep residual nets are easy to optimize, but the counterpart “plain” nets (that simply stack layers) exhibit higher training error when the depth increases; 2) Our deep residual nets can easily enjoy accuracy gains from greatly increased depth, producing results substantially better than previous networks.

[36] O. Russakovsky, J. Deng, H. Su, J. Krause, S. Satheesh, S. Ma, Z. Huang, A. Karpathy, A. Khosla, M. Bernstein, et al. Imagenet large scale visual recognition challenge. arXiv:1409.0575, 2014.

**Cited as the source for the ImageNet dataset used to evaluate their method and show the degradation problem.** (18 words, 2.4 s)

### 4. Denoising Diffusion Probabilistic Models, page 5

> Table 1: CIFAR10 results. NLL measured in bits/dim. Model IS FID NLL Test (Train) Conditional EBM [11] 8.30 37.9 JEM [17] 8.76 38.4 BigGAN ⟦[3]⟧ 9.22 14.73 StyleGAN2 + ADA (v1) [29] 10.06 2.67 Table 2: Unconditional CIFAR10 reverse process parameterization and training objective ablation. Blank entries were unstable to train and generated poor samples with out-ofrange scores.

[3] Andrew Brock, Jeff Donahue, and Karen Simonyan. Large scale GAN training for high fidelity natural image synthesis. In International Conference on Learning Representations, 2019.

**Source of comparison results for the BigGAN model on the CIFAR10 dataset.** (12 words, 1.4 s)

### 5. Superspreading and Heterogeneity in Epidemics, page 2

> Such traits are in sharp contrast to what ordinary diﬀusion and classical epidemiological models would predict and make the forecasting and control of epidemics intrinsically and notoriously hard. Therefore, the aim of the present chapter is to provide a (non-expert1) synopsis of the crucial role of spatial, probabilistic, and genetic heterogeneity in real-world epidemics. Their importance for the failure of conventional epidemiological models was already anticipated by some of the pioneers in the field ⟦[2]⟧. The “false analogy between infection in disease and the mechanism understood under the name of chemical mass action” (H.

[2] H. Heesterbeek. The law of mass-action in epidemiology: A historical perspective. In K. Cuddington and B. E. Beisner, editors, Ecological Paradigms Lost, Theor. Ecol. Ser., pages 81–105. Academic Press, Burlington, 2005.

**Cited to show that early pioneers anticipated the role of heterogeneity in the failure of conventional epidemiological models.** (18 words, 1.7 s)

### 6. Semi-Supervised Classification with Graph Convolutional Networks, page 2

> Evaluating Eq. 3 is computationally expensive, as multiplication with the eigenvector matrix Uis O(N2). Furthermore, computing the eigendecomposition of Lin the first place might be prohibitively expensive for large graphs. To circumvent this problem, it was suggested in ⟦Hammond et al. (2011)⟧ that gθ(Λ) can be well-approximated by a truncated expansion in terms of Chebyshev polynomials Tk(x) up to Kth order: gθ′ (Λ) ≈ K ˜ θ′ kTk( Λ), (4) k=0 with a rescaled˜ Λ = 2 λmax Λ−IN. λmax denotes the largest eigenvalue of L. θ′ ∈RK is now a vector of Chebyshev coefficients. The Chebyshev polynomials are recursively defined as Tk(x) = 2xTk−1(x)−Tk−2(x), with T0(x) = 1 and T1(x) = x.

David K. Hammond, Pierre Vandergheynst, and R´emi Gribonval. Wavelets on graphs via spectral graph theory. Applied and Computational Harmonic Analysis, 30(2):129–150, 2011.

**Cited for suggesting that the function can be well-approximated using a truncated expansion of Chebyshev polynomials to circumvent computational expenses.** (20 words, 1.6 s)

### 7. An Image is Worth 16x16 Words: Transformers for Image Recognition at Scale, page 2

> In particular, the best model reaches the accuracy of 88.55% on ImageNet, 90.72% on ImageNet-ReaL, 94.55% on CIFAR-100, and 77.63% on the VTAB suite of 19 tasks. 2 RELATED WORK Transformers were proposed by Vaswani et al. (2017) for machine translation, and have since become the state of the art method in many NLP tasks. Large Transformer-based models are often pre-trained on large corpora and then fine-tuned for the task at hand: BERT (⟦Devlin et al., 2019⟧) uses a denoising self-supervised pre-training task, while the GPT line of work uses language modeling as its pre-training task (Radford et al., 2018; 2019; Brown et al., 2020). Naive application of self-attention to images would require that each pixel attends to every other pixel.

Jacob Devlin, Ming-Wei Chang, Kenton Lee, and Kristina Toutanova. BERT: Pre-training of deep bidirectional transformers for language understanding. In NAACL, 2019.

**Cited as an example of a large Transformer-based model that uses a denoising self-supervised pre-training task before fine-tuning.** (18 words, 1.6 s)

### 8. Learning Transferable Visual Models From Natural Language Supervision, page 2

> While standard image models jointly train an image feature extractor and a linear classifier to predict some label, CLIP jointly trains an image encoder and a text encoder to predict the correct pairings of a batch of (image, text) training examples. At test time the learned text encoder synthesizes a zero-shot linear classifier by embedding the names or descriptions of the target dataset’s classes. classification datasets by scoring target classes based on their dictionary of learned visual n-grams and predicting the one with the highest score. Adopting more recent architectures and pre-training approaches, VirTex (⟦Desai & Johnson, 2020⟧), ICMLM (Bulent Sariyildiz et al., 2020), and ConVIRT (Zhang et al., 2020) have recently demonstrated the potential of transformer-based language modeling, masked language modeling, and contrastive objectives to learn image representations from text. While exciting as proofs of concept, using natural language supervision for image representation learning is still rare.

Desai, K. and Johnson, J. Virtex: Learning visual representations from textual annotations. arXiv preprint arXiv:2006.06666, 2020.

**One of the approaches showing the potential of modern pre-training methods to learn image representations from text.** (17 words, 3.0 s)

### 9. Language Models are Few-Shot Learners, page 3

> Second, the potential to exploit spurious correlations in training data fundamentally grows with the expressiveness of the model and the narrowness of the training distribution. This can create problems for the pre-training plus fine-tuning paradigm, where models are designed to be large to absorb information during pre-training, but are then fine-tuned on very narrow task distributions. For instance ⟦[HLW+20]⟧ observe that larger models do not necessarily generalize better out-of-distribution. There is evidence that suggests that the generalization achieved under this paradigm can be poor because the model is overly specific to the training distribution and does not generalize well outside it [YdC+19, MPL19].

[HLW+20] Dan Hendrycks, Xiaoyuan Liu, Eric Wallace, Adam Dziedzic, Rishabh Krishnan, and Dawn Song. Pretrained transformers improve out of distribution robustness. arXiv preprint arXiv:2004.06100, 2020.

**Cited as an observation that larger models do not necessarily generalize better out-of-distribution.** (13 words, 3.0 s)

### 10. Beyond the Price at the Pump: Energy News and Inflation Expectations, page 2

> The news media can supply this context by inferring causes of price changes and discussing likely consequences. A large literature finds that expectations are sensitive to energy prices. Coibion and Gorodnichenko (2015) show that rising oil prices can account for the increase in U.S. household inflation expectations between 2009 and 2011. ⟦Binder (2018)⟧ finds that households weight gasoline prices in their inflation perceptions roughly in line with gasoline’s share in household expenditures and that the sensitivity of inflation expectations to the price at the pump declines with the forecast horizon.1 A second literature examines how news coverage influences inflation expectations through the dissemination of information. Carroll (2003) shows that household inflation expectations adjust more quickly toward professional forecasts when inflation receives greater media coverage.

Binder, Carola Conces (2018). “Inflation Expectations and the Price at the Pump,” Journal of Macroeconomics 58, 1-18.

**Cited for findings on how households weight gasoline prices in inflation perceptions and how expectation sensitivity to pump prices declines over longer forecast horizons.** (24 words, 1.6 s)

### 11. Training Compute-Optimal Large Language Models, page 2

> FLOPs(𝑁,𝐷)=𝐶 The functions 𝑁𝑜𝑝𝑡(𝐶), and 𝐷𝑜𝑝𝑡(𝐶)describe the optimal allocation of a computational budget 𝐶. We empirically estimate these functions based on the losses of over 400 models, ranging from under 70M to over 16B parameters, and trained on 5B to over 400B tokens – with each model configuration trained for several diﬀerent training horizons. Our approach leads to considerably diﬀerent results than that of ⟦Kaplan et al. (2020)⟧. We highlight our results in Figure 1 and how our approaches diﬀer in Section 2.

J. Kaplan, S. McCandlish, T. Henighan, T. B. Brown, B. Chess, R. Child, S. Gray, A. Radford, J. Wu, and D. Amodei. Scaling laws for neural language models. arXiv preprint arXiv:2001.08361, 2020.

**Cited as having results that are considerably different from those obtained by the authors' approach.** (15 words, 1.3 s)

### 12. EfficientNet: Rethinking Model Scaling for Convolutional Neural Networks, page 2

> Figure 2 illustrates the difference between our scaling method and conventional methods. Intuitively, the compound scaling method makes sense because if the input image is bigger, then the network needs more layers to increase the receptive field and more channels to capture more fine-grained patterns on the bigger image. In fact, previous theoretical (Raghu et al., 2017; Lu et al., 2018) and empirical results (⟦Zagoruyko & Komodakis, 2016⟧) both show that there exists certain relationship between network width and depth, but to our best knowledge, we are the first to empirically quantify the relationship among all three dimensions of network width, depth, and resolution. We demonstrate that our scaling method work well on existing MobileNets (Howard et al., 2017; Sandler et al., 2018) and ResNet (He et al., 2016).

Zagoruyko, S. and Komodakis, N. Wide residual networks. BMVC, 2016.

**Cited as an empirical result showing that a relationship exists between network width and depth.** (15 words, 1.8 s)

### 13. TransferTransfo: A Transfer Learning Approach for Neural Network Based Conversational Agents, page 3

> These additional embeddings are learned on the PERSONA-CHAT dataset during the fine-tuning phase. The input of the self-attention block of the Transformer model is then the sum of the three types of embeddings (word, dialog-state and positional) for each word. Separation tokens may also be added to further separate each utterances of the dialog as it is commonly done for Transformer’s inputs (Radford et al., 2018; ⟦Devlin et al., 2018⟧). Another simple adaptation from pre-training to finetuning is to promote an invariance to personality sentence ordering by reusing the same positional embeddings for each personality sentences.

Devlin, J.; Chang, M.-W.; Lee, K.; and Toutanova, K. 2018. BERT: Pre-training of Deep Bidirectional Transformers for Language Understanding. arXiv:1810.04805 [cs]. arXiv: 1810.04805.

**One of the works showing that separation tokens are commonly added to separate utterances in inputs for Transformers.** (18 words, 1.7 s)

### 14. Superspreading and Heterogeneity in Epidemics, page 2

> Today, we can draw on cross-fertilizations from network and game theory and the emerging field of eco-evolutionary dynamics to substantiate such worries. The notion of superspreading can serve as a guiding theme. In a narrow sense, it refers to the strong variability in the number of secondary infections or “oﬀspring” of a contagious pathogen carrier ⟦[3]⟧. This probabilistic heterogeneity or so-called overdispersion (compared to an idealized test-tube reaction) means that the majority of all infections is not caused by typical encounters but by a small number of exceptional superspreading events.

[3] J. O. Lloyd-Smith et al. Superspreading and the eﬀect of individual variation on disease emergence. Nature, 438:355–359, 2005.

**Cited for the definition of superspreading as the strong variability in the number of secondary infections from a contagious pathogen carrier.** (21 words, 1.6 s)

### 15. Attention Is All You Need, page 2

> 1 Introduction Recurrent neural networks, long short-term memory ⟦[13]⟧ and gated recurrent [7] neural networks in particular, have been firmly established as state of the art approaches in sequence modeling and transduction problems such as language modeling and machine translation [35, 2, 5]. Numerous efforts have since continued to push the boundaries of recurrent language models and encoder-decoder architectures [38, 24, 15].

[13] Sepp Hochreiter and Jürgen Schmidhuber. Long short-term memory. Neural computation, 9(8):1735–1780, 1997.

**Cited as an established state-of-the-art recurrent neural network approach for sequence modeling and transduction problems.** (15 words, 2.0 s)

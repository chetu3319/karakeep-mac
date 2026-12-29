# Explain: what Gemini answered

Task 1 of `2026-12-29-explain.md`, run on 2026-12-29 with `gemini-3.8-flash`, thinking level low. **Result: 8 of 8 on the new passages,
and none says the opposite of the paper.** The plan asks for 7. The judgement is Claude's own, and nobody else has checked it.

| Passages | True and helpful |
| --- | --- |
| 1–27, the ones Apple's model was tried on; the instructions were adjusted on them | 26 of 27 |
| 28–35, chosen after the instructions were final, and asked once before judging | **8 of 8** |

- **Time:** 1.6 to 3.4 seconds, 2.3 in the middle.
- **Size:** about 3080 tokens sent and 67 received, thinking included.
- **Cost:** 0.51 US cents in the middle and 0.80 at most, worked out from the measured tokens at the prices from 1 January 2027
  ($1.50 and $7.50 for a million). Until then it is half that.

One request holds the title, the abstract, the text around the passage as numbered sentences, and the passage. The answer is the
explanation and the number of the sentence it rests on, so a source is always word for word in the paper. Headings, fragments and the
passage itself get no number. The answers differ a little from run to run.

Only published papers were sent. Tool: `apple/scripts/explain-try.swift`.

## Worst answers

- **26** says that all earlier language models read in only one direction. The paper says less.
- **24** says "often" where the paper says "can".
- **Example** makes up numbers, as it is asked to, but in 13 they could be taken for the paper's. The app
  now asks for the example to begin with "Suppose", which wasn't yet so in the answers below.

## Simpler and Example, on five passages

### Simpler

- **1:** The authors suspect that when tracking longer lists of details, the comparison scores become huge numbers. This pushes the system into flat zones where changes are tiny, making it very hard to learn.
- **13:** A computer program's mistakes decrease in a smooth, predictable pattern as you give it more data, a bigger brain, or more computing power. This pattern holds true across massive changes in size. Meanwhile, changing other design choices, like making the program's brain wider or deeper, barely makes a difference.
- **18:** When a company has little competition for hiring workers, it can pay them less than the true value of their work. A sensible minimum wage can stop this unfair pay without causing people to lose their jobs.
- **22:** If both models can take any mathematical shape without limits, there is only one best outcome. The maker learns to copy real data perfectly, leaving the checker with a 1 in 2 chance of guessing right, like flipping a coin.
- **34:** This recipe blends a network's information using a special filter. It first breaks the network data down into simple patterns, adjusts each pattern with the filter, and then recombines them into a new result. The output is a freshly updated set of values for the entire network.

### Example

- **1:** The authors suspect that long vectors produce huge multiplication totals. For instance, adding many numbers might yield an extreme score like 100 rather than 2. Fed into the probability formula, such huge inputs flatten its slope almost to zero, which severely stalls the model's learning updates.
- **13:** Language model error drops in a steady, predictable way as model size, data, or computing power grows. For example, multiplying computing power by ten might reliably cut prediction mistakes by half across a ten-million-fold expansion. Meanwhile, structural choices like making the network deeper instead of wider make very little difference.
- **18:** If an isolated warehouse generates twenty dollars of value per hour from an employee but pays only twelve because workers lack other local options, it exercises monopsony power. A legal wage floor of fifteen dollars forces the warehouse to share more of that value. Because the worker still generates a profit, the firm keeps the job.
- **22:** If a painter learns to forge a master's style perfectly, an appraiser cannot tell the copy from an original. With any possible technique available, there is only one final outcome: the forger reproduces the true art style exactly. The appraiser can only guess at random, assigning a probability of 1/2 to every piece.
- **34:** To filter values across a network, this formula transforms node data into graph frequencies, alters them, and converts them back. For example, if two connected rooms have temperatures of 10 and 20 degrees, the network matrices break this into base patterns, multiply them by tuning weights, and recombine them into smoothed room temperatures.

## The answers, with the final wording

### 1. Hedged claim (arXiv 1706.03762, page 4, 2.1 s, 3731 tokens in, 60 out, 0.60 cents)

**Passage:** We suspect that for large values of dk, the dot products grow large in magnitude, pushing the softmax function into regions where it has extremely small gradients

**Explanation:** The authors suspect that when key vectors have large lengths, their dot products become very large. This pushes the softmax function, which turns numbers into probabilities, into ranges where its slopes become tiny, making network training difficult.

**Source:** “To counteract this effect, we scale the dot products by 1 √dk .”

**True and helpful?** Yes.

### 2. Definition (arXiv 1706.03762, page 3, 3.0 s, 3632 tokens in, 67 out, 0.60 cents)

**Passage:** An attention function can be described as mapping a query and a set of key-value pairs to an output, where the query, keys, values, and output are all vectors.

**Explanation:** An attention process works like a lookup. It takes a request vector called a query and matches it against a set of tagged data items, each consisting of a key vector paired with a value vector. The operation converts these inputs into a single output vector.

**Source:** “The output is computed as a weighted sum 3 Scaled Dot-Product Attention Multi-Head Attention Figure 2: (left) Scaled Dot-Product Attention. (right) Multi-Head Attention consists of several attention layers running in parallel. of the values, where the weight assigned to each value is computed by a compatibility function of the query with the corresponding key.”

**True and helpful?** Yes.

### 3. Equation as text (arXiv 1706.03762, page 4, 3.1 s, 3685 tokens in, 77 out, 0.61 cents)

**Passage:** Attention(Q,K,V) = softmax(QKT √dk )V (1)

**Explanation:** This formula calculates attention outputs for multiple items at once. It takes query, key, and value matrices, multiplies the queries by the transposed keys, and divides by the square root of the key dimension. Finally, converting these scores into probabilities with a softmax function weights the value matrix to produce the result.

**Source:** “We compute the dot products of the query with all keys, divide each by √dk, and apply a softmax function to obtain the weights on the values.”

**True and helpful?** Yes.

### 4. Equation as a picture (arXiv 1706.03762, page 4, 3.0 s, 4765 tokens in, 71 out, 0.77 cents)

**Passage:** Attention(Q,K,V) = softmax(QKT √dk )V (1)

**Explanation:** This formula calculates attention outputs from query, key, and value matrices. It multiplies queries with keys, divides by the square root of the key dimension, and converts these scores into weights using softmax. Finally, it multiplies these weights by the value matrix to produce the result.

**Source:** “We compute the dot products of the query with all keys, divide each by √dk, and apply a softmax function to obtain the weights on the values.”

**True and helpful?** Yes.

### 5. Results (arXiv 1512.03385, page 1, 1.9 s, 3306 tokens in, 75 out, 0.55 cents)

**Passage:** When deeper networks are able to start converging, a degradation problem has been exposed: with the network depth increasing, accuracy gets saturated (which might be unsurprising) and then degrades rapidly. Unexpectedly, such degradation is not caused by overfitting, and adding more layers to a suitably deep model leads to higher training error, as reported in [11, 42] and thoroughly verified by

**Explanation:** Once deeper networks begin successfully learning, a new difficulty appears: as more layers are added, performance levels off and then quickly drops. Surprisingly, this drop does not come from memorizing training data. Instead, stacking layers onto an already deep model directly causes worse performance on the training data itself.

**Source:** “The deeper network has higher training error, and thus test error.”

**True and helpful?** Yes.

### 6. Limitation, hedged (arXiv 2005.14165, page 34, 2.2 s, 3424 tokens in, 57 out, 0.56 cents)

**Passage:** A limitation, or at least uncertainty, associated with few-shot learning in GPT-3 is ambiguity about whether few-shot learning actually learns new tasks “from scratch” at inference time, or if it simply recognizes and identifies tasks that it has learned during training.

**Explanation:** It is unclear whether GPT-3 truly masters unfamiliar skills when given a few examples during use. Instead, the model might merely be spotting tasks that it previously encountered and learned during its earlier training.

**Source:** “Even organizing diverse demonstrations during pre-training and identifying them at test time would be an advance for language models, but nevertheless understanding precisely how few-shot learning works is an important unexplored direction for future research.”

**True and helpful?** Yes.

### 7. Physics, results (arXiv 1602.03837, page 1, 2.3 s, 2741 tokens in, 72 out, 0.47 cents)

**Passage:** The signal was observed with a matched-filter signal-to-noise ratio of 24 and a false alarm rate estimated to be less than 1 event per 203 000 years, equivalent to a significance greater

**Explanation:** Comparing the data against predicted wave patterns yielded a signal 24 times stronger than the background noise. The authors estimate that random detector noise would mimic such an event less than once every 203,000 years, giving the detection exceptionally high statistical certainty.

**Source:** “Subsequently, matched-filter analyses that use relativistic models of compact binary waveforms [44] recovered GW150914 as the most significant event from each detector for the observations reported here.”

**True and helpful?** Yes.

### 8. Economics, abstract (arXiv 2111.13692, page 1, 2.2 s, 2471 tokens in, 72 out, 0.42 cents)

**Passage:** Sectoral minimum wages lead to negative employment effects in slightly concentrated or more competitive labor markets. This effect weakens with increasing concentration and, ultimately, becomes positive in highly concentrated or monopsonistic markets.

**Explanation:** Industry-specific minimum wages reduce jobs in competitive markets where many employers compete for workers. As fewer firms dominate hiring in a market, this job-loss effect diminishes. Eventually, in markets heavily dominated by one or few buyers of labor, introducing a minimum wage actually increases employment.

**Source:** “Overall, the results lend empirical support to the monopsony argument, implying that conventional minimum wage effects on employment conceal heterogeneity across market forms.”

**True and helpful?** Yes.

### 9. Epidemiology (arXiv 2202.13477, page 2, 2.2 s, 2855 tokens in, 63 out, 0.48 cents)

**Passage:** One then speaks of a “high tail risks” due to an uncomfortable combination of the large size and impact of an expected event with its estimated small likelihood.

**Explanation:** High tail risks occur when rare events carry disproportionately massive consequences. In such situations, an anticipated event has a very low estimated probability of happening, but it creates a severely large scale and severe impact if it actually takes place.

**Source:** “Rare chains of micro-scale fluctuations may occasionally get heftily magnified into large erratic outbreaks.”

**True and helpful?** Yes.

### 10. Computer vision, dense terms (arXiv 2010.11929, page 4, 2.4 s, 4239 tokens in, 79 out, 0.70 cents)

**Passage:** In CNNs, locality, two-dimensional neighborhood structure, and translation equivariance are baked into each layer throughout the whole model. In ViT, only MLP layers are local and translationally equivariant, while the self-attention layers are global.

**Explanation:** Convolutional networks inherently process nearby image pixels together, preserve 2D layout, and treat identical patterns the same regardless of position across every layer. In the Vision Transformer, only feedforward layers process individual positions independently and consistently. Its self-attention layers instead connect all image patches across the entire image at once.

**Source:** “We note that Vision Transformer has much less image-specific inductive bias than CNNs.”

**True and helpful?** Yes.

### 11. Algorithm step (arXiv 1412.6980, page 2, 2.2 s, 4057 tokens in, 62 out, 0.66 cents)

**Passage:** However, these moving averages are initialized as (vectors of) 0’s, leading to moment estimates that are biased towards zero, especially during the initial timesteps, and especially when the decay rates are small (i.e. the βs are close to 1).

**Explanation:** Because the running averages start at zero, their values artificially underestimate the true values by staying too close to zero. This distortion is strongest in the early optimization steps and becomes worse when the decay rates are set close to 1.

**Source:** “The good news is that this initialization bias can be easily counteracted, resulting in bias-corrected estimates mt and vt.”

**True and helpful?** Yes. "Decay rates set close to 1" follows the paper's own confusing wording.

### 12. Unseen: hypothesis (arXiv 1512.03385, page 2, 2.0 s, 3574 tokens in, 53 out, 0.58 cents)

**Passage:** We hypothesize that it is easier to optimize the residual mapping than to optimize the original, unreferenced mapping.

**Explanation:** The authors hypothesize that training network layers to learn the difference, or residual, between an input and the target output is easier than training them to learn the complete target output from scratch.

**Source:** “Formally, denoting the desired underlying mapping as H(x), we let the stacked nonlinear layers fit another mapping of F(x) := H(x)−x.”

**True and helpful?** Yes.

### 13. Unseen: results (arXiv 2001.08361, page 1, 1.9 s, 2238 tokens in, 81 out, 0.40 cents)

**Passage:** The loss scales as a power-law with model size, dataset size, and the amount of compute used for training, with some trends spanning more than seven orders of magnitude. Other architectural details such as network width or depth have minimal effects within a wide range.

**Explanation:** Prediction error drops predictably according to a mathematical power law as the model's parameter count, training data volume, and total computing power increase, holding true across more than seven orders of magnitude. In contrast, specific structural design choices, like how wide or deep the network is, have very little impact across a broad range.

**Source:** “We study empirical scaling laws for language model performance on the cross-entropy loss.”

**True and helpful?** Yes.

### 14. Unseen: limitation (arXiv 2103.00020, page 18, 2.5 s, 3771 tokens in, 67 out, 0.62 cents)

**Passage:** On datasets with training splits, the performance of zeroshot CLIP is on average competitive with the simple su-

**Explanation:** Across datasets that have training data available, CLIP tested without task-specific training performs about as well on average as a standard, simple supervised system. That benchmark uses basic features from a ResNet-50 network paired with a simple linear model.

**Source:** “Similarly, for only 6 datasets are the accuracy improvements statistically significant when calculated using a one-sided binomial test. pervised baseline of a linear classifier on top of ResNet-50 features.”

**True and helpful?** Yes, though the passage was cut off in the middle of a word (the test's fault).

### 15. Unseen: epidemiology (arXiv 2004.03934, page 1, 2.1 s, 2475 tokens in, 58 out, 0.41 cents)

**Passage:** We find that not all kernels are able to push the epidemic dynamics below the epidemic threshold, with some containment measures only able to reduce the rate of the exponential growth of newly infected individuals.

**Explanation:** Certain patterns of declining infectivity over time fail to bring transmission below the tipping point needed to halt an outbreak. Instead, some interventions merely slow down how quickly new infections multiply, without stopping exponential growth entirely.

**Source:** “When the containment measures are too mild to achieve the halting of the epidemics, i.e. λ>λc, we quantify the impact of the adopted measures in reducing the rate of the exponential growth.”

**True and helpful?** Yes.

### 16. Unseen: equation (arXiv 1412.6980, page 2, 3.4 s, 3668 tokens in, 256 out, 0.74 cents)

**Passage:** mt ←β1·mt−1 + (1−β1)·gt (Update biased first moment estimate)

**Explanation:** This formula updates the running average of the gradient, which estimates its mean. It multiplies the previous average by a decay rate and adds the current gradient multiplied by one minus that rate, producing a new average that weights recent gradients more heavily than older ones.

**Source:** “The algorithm updates exponential moving averages of the gradient (mt) and the squared gradient (vt) where the hyper-parameters β1,β2 ∈[0,1) control the exponential decay rates of these moving averages.”

**True and helpful?** Yes.

### 17. Unseen: footnote with mathematics (arXiv 1706.03762, page 4, 2.3 s, 3785 tokens in, 71 out, 0.62 cents)

**Passage:** To illustrate why the dot products get large, assume that the components of q and k are independent random variables with mean 0 and variance 1. Then their dot product, q· k= dk i=1 qiki, has mean 0 and variance dk.

**Explanation:** If the numbers in two vectors are independent with an average of 0 and a spread of 1, multiplying and adding them together yields a result centered at 0. However, its spread equals the vector length, showing that larger vector lengths produce much bigger dot products.

**Source:** “We suspect that for large values of dk, the dot products grow large in magnitude, pushing the softmax function into regions where it has extremely small gradients 4.”

**True and helpful?** Yes.

### 18. Unseen: economics, theory (arXiv 2111.13692, page 2, 2.4 s, 3191 tokens in, 57 out, 0.52 cents)

**Passage:** When commanding monopsony power, firms mark down wages below workers’ marginal productivity. In such a setting, an adequate minimum wage can counteract monopsony power without having adverse consequences on employment.

**Explanation:** When employers face little competition for workers, they can set pay lower than the value those workers actually produce. Under these conditions, establishing a suitable minimum wage can curb this employer leverage without reducing jobs.

**Source:** “Many of these studies refer to firms’ monopsony power to reconcile the absence of negative employment effects of minimum wages with theory.”

**True and helpful?** Yes.

### 19. Unseen: astronomy (arXiv 1602.03837, page 1, 1.9 s, 3080 tokens in, 67 out, 0.51 cents)

**Passage:** Einstein understood that gravitational-wave amplitudes would be remarkably small; moreover, until the Chapel Hill conference in 1957 there was significant debate about the physical reality of gravitational waves [3].

**Explanation:** Einstein realized that gravitational waves, ripples stretching and compressing space, would produce extremely tiny signals. Furthermore, physicists actively argued about whether these waves truly existed as physical phenomena or were merely mathematical artifacts until a meeting at Chapel Hill in 1957.

**Source:** “INTRODUCTION In 1916, the year after the final formulation of the field equations of general relativity, Albert Einstein predicted the existence of gravitational waves.”

**True and helpful?** Yes.

### 20. Final: neuroscience, hedged (arXiv 2304.02873, page 1, 2.0 s, 2128 tokens in, 59 out, 0.36 cents)

**Passage:** We first review the possibility that slow waves during NREM sleep contribute to memory selection by using sequential firing patterns and the existence of up and down states.

**Explanation:** Researchers examine whether low-frequency brain waves during deep, dreamless sleep help choose which memories to preserve. They explore how these waves trigger neurons to fire in specific orders and alternate between active and inactive electrical phases.

**Source:** “First, we consider that two features of slow waves: sequential firing patterns along the propagation of slow waves and the existence of up and down states may contribute to the selection for memory consolidation.”

**True and helpful?** Yes.

### 21. Final: economics (arXiv 2108.13356, page 1, 1.6 s, 2578 tokens in, 53 out, 0.43 cents)

**Passage:** Thirdly, remote work is polarised along the skill axis: workers with in-demand skills attract profitable jobs, while othersfaceintensecompetitionandobtainlowwages.

**Explanation:** Remote employment is divided by worker expertise. Individuals with highly sought-after abilities secure lucrative positions. Conversely, workers lacking those skills must fight hard for employment and earn lower pay.

**Source:** “And how do skill requirements aﬀect competition for employment and wages?”

**True and helpful?** Yes.

### 22. Final: theory (arXiv 1406.2661, page 1, 1.9 s, 2232 tokens in, 79 out, 0.39 cents)

**Passage:** In the space of arbitrary functions Gand D, a unique solution exists, with Grecovering the training data distribution and Dequal to 1 2 everywhere.

**Explanation:** If the generator and discriminator can be any mathematical function, this competition has only one best outcome. In this ideal solution, the generator perfectly replicates the training data patterns. Consequently, the discriminator cannot distinguish real data from fake data, predicting a fifty-fifty chance, or one-half, for every input.

**Source:** “This framework corresponds to a minimax two-player game.”

**True and helpful?** Yes.

### 23. Final: equation as a picture (arXiv 1406.2661, page 3, 3.1 s, 4969 tokens in, 76 out, 0.80 cents)

**Passage:** min G max D V(D,G) = Ex∼pdata(x)[log D(x)] + Ez∼pz (z)[log(1−D(G(z)))]. (1)

**Explanation:** This formula defines the training objective for the two competing models. It takes real data and generated fake data, calculating the discriminator's average success at identifying real samples and spotting fakes. The discriminator aims to maximize this score, while the generator simultaneously adjusts its parameters to minimize it by fooling the discriminator.

**Source:** “This framework corresponds to a minimax two-player game.”

**True and helpful?** Yes.

### 24. Final: statistics, limitation (arXiv 0706.1062, page 1, 2.6 s, 2419 tokens in, 64 out, 0.41 cents)

**Passage:** Commonly used methods for analyzing power-law data, such as least-squares fitting, can produce substantially inaccurate estimates of parameters for power-law distributions, and even in cases where such methods return accurate answers they are still unsatisfactory because they give no indication of whether the data obey a power law at all.

**Explanation:** Standard techniques like least-squares fitting often yield highly inaccurate power-law parameters. Furthermore, even when these methods calculate accurate numbers, they are deficient because they cannot reveal whether the underlying data actually follow a power law in the first place.

**Source:** “Unfortunately, the detection and characterization of power laws is complicated by the large fluctuations that occur in the tail of the distribution—the part of the distribution representing large but rare events— and by the diﬃculty of identifying the range over which power-law behavior holds.”

**True and helpful?** Yes, but "often" is stronger than the paper's "can".

### 25. Final: dense mathematics (arXiv 1312.6114, page 1, 2.4 s, 2468 tokens in, 59 out, 0.41 cents)

**Passage:** Unfortunately, the common mean-field approach requires analytical solutions of expectations w.r.t. the approximate posterior, which are also intractable in the general case.

**Explanation:** Standard variational methods simplify hidden variables by treating them as mutually independent. However, this approach requires exact mathematical formulas for averages calculated under that simplified distribution. For most general or complex models, these formulas cannot be solved.

**Source:** “The variational Bayesian (VB) approach involves the optimization of an approximation to the intractable posterior.”

**True and helpful?** Yes.

### 26. Final: definition (arXiv 1810.04805, page 1, 2.6 s, 2446 tokens in, 66 out, 0.42 cents)

**Passage:** Unlike recent language representation models (Peters et al., 2018a; Radford et al., 2018), BERT is designed to pretrain deep bidirectional representations from unlabeled text by jointly conditioning on both left and right context in all layers.

**Explanation:** Earlier language models read text in only one direction. In contrast, BERT trains on unannotated text by looking at words from both the left and right sides simultaneously across every layer. This lets it build deep representations that fully capture surrounding context.

**Source:** “The two approaches share the same objective function during pre-training, where they use unidirectional language models to learn general language representations.”

**True and helpful?** **No.** The paper does not say that all earlier models read in only one direction.

### 27. Final: results (arXiv 2107.03374, page 1, 2.4 s, 2967 tokens in, 84 out, 0.51 cents)

**Passage:** On HumanEval, a new evaluation set we release to measure functional correctness for synthesizing programs from docstrings, our model solves 28.8% of the problems, while GPT-3 solves 0% and GPT-J solves 11.4%.

**Explanation:** To test whether models can write working Python code from descriptive text, a new benchmark called HumanEval was created. On this test, the Codex model successfully solves 28.8% of the tasks. In comparison, the alternative model GPT-J solves only 11.4%, and GPT-3 solves 0%.

**Source:** “We introduce Codex, a GPT language model finetuned on publicly available code from GitHub, and study its Python code-writing capabilities.”

**True and helpful?** Yes.

### 28. New: climate (arXiv 2212.04474, page 1, 2.3 s, 2632 tokens in, 93 out, 0.46 cents)

**Passage:** Decline of aerosol emissions since 2010 should increase the 1970-2010 global warming rate of 0.18°C per decade to a post-2010 rate of at least 0.27°C per decade.

**Explanation:** Because airborne particle pollution reflects heat, reducing its emissions since 2010 is expected to speed up climate change. The authors anticipate that this drop will raise the global warming pace from 0.18°C per decade, observed between 1970 and 2010, to at least 0.27°C per decade afterward.

**Source:** “Equilibrium global warming including slow feedbacks for today’s human-made greenhouse gas (GHG) climate forcing (4.1 W/m2) is 10°C, reduced to 8°C by today’s aerosols.”

**True and helpful?** Yes.

### 29. New: microbiology, theory (arXiv 1605.06086, page 1, 3.1 s, 2558 tokens in, 60 out, 0.43 cents)

**Passage:** Second, the newly resistant bacterium must proliferate such that its resistance-encoding gene spreads in the local bacterial population and cannot be wiped out through random fluctuations in the number of organisms carrying this gene.

**Explanation:** The bacterium that gained resistance must multiply enough for its protective gene to become common in the surrounding bacterial community. This population increase ensures that chance variations in the number of surviving carriers will not accidentally eliminate the gene entirely.

**Source:** “For a new, antibiotic-resistant, infectious bacterial strain to become a clinical problem, three events must occur.”

**True and helpful?** Yes.

### 30. New: economics, results (arXiv 2612.37441, page 1, 2.3 s, 2241 tokens in, 75 out, 0.39 cents)

**Passage:** For comparable increases in the inflation signal, the peak response of short- and long-term inflation expectations is more than twice as large when coverage reports that the pressures will last longer.

**Explanation:** When energy news indicates that price increases will persist rather than be temporary, people's near-term and future inflation expectations jump much higher. Specifically, for similar news reports of rising prices, the maximum increase in these expected inflation rates is more than doubled if articles state the pressure will endure.

**Source:** “The reported persistence of price pressures affects how strongly agents adjust their expectations, with greater perceived persistence amplifying the response to a given directional signal.”

**True and helpful?** Yes.

### 31. New: genomics, hedged (arXiv 2202.07171, page 1, 2.9 s, 2453 tokens in, 46 out, 0.40 cents)

**Passage:** We conduct simulation studies to demonstrate that the efficiency of these DNA repair pathways may be inferred from the time-series patterns in the RNA structure of CRISPR repeats.

**Explanation:** Computer simulations show that scientists might determine how effectively bacterial DNA repair systems work by tracking how the RNA shapes of repetitive CRISPR sequences change over time.

**Source:** “We first examine how the RNA structures of CRISPR repeats change over time by visualizing and analyzing the time-series patterns of CRISPR arrays associated with different Cas system types.”

**True and helpful?** Yes.

### 32. New: cosmology, negative result (arXiv 9805201, page 2, 2.0 s, 3625 tokens in, 69 out, 0.60 cents)

**Passage:** Presently, none of these eﬀects reconciles the data with ΩΛ = 0 and q0 ≥ 0.

**Explanation:** Currently, none of the studied sources of systematic error can explain the observations using a universe with zero vacuum energy density and a non-accelerating expansion rate. The supernova measurements continue to contradict models that lack dark energy or do not speed up in their expansion.

**Source:** “We estimate the likely eﬀect of several sources of systematic error, including progenitor and metallicity evolution, extinction, sample selection bias, local perturbations in the expansion rate, gravitational lensing, and sample contamination.”

**True and helpful?** Yes.

### 33. New: definition (arXiv 2006.11239, page 2, 2.7 s, 4821 tokens in, 67 out, 0.77 cents)

**Passage:** Transitions of this chain are learned to reverse a diffusion process, which is a Markov chain that gradually adds noise to the data in the opposite direction of sampling until signal is destroyed.

**Explanation:** A diffusion process systematically corrupts data by adding noise step by step until all recognizable information is lost. The model is trained to invert this breakdown. By learning each backward step of the chain, it can turn random noise back into realistic data during sampling.

**Source:** “A diffusion probabilistic model (which we will call a “diffusion model” for brevity) is a parameterized Markov chain trained using variational inference to produce samples matching the data after finite time.”

**True and helpful?** Yes.

### 34. New: equation as a picture (arXiv 1609.02907, page 2, 3.0 s, 4838 tokens in, 65 out, 0.77 cents)

**Passage:** gθ ⋆x= UgθU⊤x, (3)

**Explanation:** This formula defines how to filter a signal across a graph. It takes the node values, converts them into frequency components using graph eigenvectors, scales each component by a filter value, and converts the result back into node values across the network.

**Source:** “1 1 where U is the matrix of eigenvectors of the normalized graph Laplacian L= IN−D− 2 AD− 2 = UΛU⊤, with a diagonal matrix of its eigenvalues Λ and U⊤x being the graph Fourier transform of x.”

**True and helpful?** Yes.

### 35. New: results (arXiv 2203.15556, page 1, 2.0 s, 2839 tokens in, 85 out, 0.49 cents)

**Passage:** We find that current large language models are significantly undertrained, a consequence of the recent focus on scaling language models whilst keeping the amount of trainingdataconstant. Bytrainingover400languagemodelsrangingfrom70milliontoover16billion parameters on 5 to 500 billion tokens, we find that for compute-optimal training, the model size and the number of training tokens should be scaled equally: for every doubling of model size the number of training tokens should also be doubled.

**Explanation:** Existing large language models are significantly undertrained because practitioners expanded model sizes without increasing training data. By training over 400 models with 70 million to over 16 billion parameters across 5 to 500 billion text tokens, the researchers find optimal compute efficiency requires doubling the training tokens every time model size doubles.

**Source:** “Instead, we find that model size and the number of training tokens should be scaled in equal proportions.”

**True and helpful?** Yes.

# Explain: what Apple's on-device model answered

Task 1 of `2026-12-29-explain.md`, run on 2026-12-29. **Result: 5 of 8, under the 6 of 8 that the plan asks for, so the work
stopped here.**

- Mac: Apple M3 Pro, 18 GB of memory, macOS 27.0.1.
- Model: available, "AFM 3 Core Advanced", `contextSize` 8,192 tokens. It takes pictures; it has no reasoning mode.
- Time: 2.1 to 6.2 seconds for an answer with its source, 3.1 in the middle, on a busy Mac.
- Tool: `apple/scripts/explain-try.swift`.

| Passages | True and helpful |
| --- | --- |
| 1–11, which the instructions were tuned on | 9 of 11 |
| 12–19, first unseen, then used for one last change | 5 of 8 |
| 20–27, chosen after the instructions were final | **5 of 8** |

The last line is the fair one. "True and helpful" is Claude's own judgement, and nobody else has checked it.

## What was learned

- **Little context is better.** With 2,000 characters on each side and the abstract, it explained those and not the passage. Now one
  request says what the passage's terms mean, with 700 characters before it; a second sees only the passage and those meanings.
  A formula also gets the text before it.
- **Never ask it to copy a quote.** It ran on until it was stopped. It now picks the number of a sentence, so a source is always word
  for word in the paper. The sentence it picks is related to the passage, but not always proof of the explanation.
- **"Everyday words only" makes it wrong.** It swaps terms for vaguer ones. Keeping the term with its meaning beside it is more
  often true, but less plain.
- **Its mistakes sound as sure as its right answers** (13 says the opposite of the paper), and checking the source doesn't catch them.
- Apple's safety check refused a harmless sentence on epidemics when the answer was asked for as structured data. With the setting
  for rewriting existing text (`permissiveContentTransformations`, plain text only) it was answered.

Not tried: Simpler and Example, and any iPad, which may have a smaller model.

## The answers, with the final wording

### 1. Hedged claim (arXiv 1706.03762, page 4, 2.3 s, and 3.1 s with the source)

**Passage:** We suspect that for large values of dk, the dot products grow large in magnitude, pushing the softmax function into regions where it has extremely small gradients

**Meanings:** dk = dimension size of vectors; softmax = function that turns large numbers into small probabilities

**Explanation:** The authors suspect that when dk (the size of the vectors) is large, the dot products become very big. This pushes the softmax function (the tool that turns big numbers into small chances) into places where its slopes are almost zero.

**Quote:** “To counteract this effect, we scale the dot products by 1 √dk .” (found in the paper)

**True and helpful?** Yes.

### 2. Definition (arXiv 1706.03762, page 3, 3.2 s, and 4.0 s with the source)

**Passage:** An attention function can be described as mapping a query and a set of key-value pairs to an output, where the query, keys, values, and output are all vectors.

**Meanings:** attention function = process of mapping inputs to outputs using vectors; query = input vector used to find matches; keys = reference vectors for matching; values = data vectors to be used; output = result vector from the mapping

**Explanation:** An attention function turns a query and a set of key-value pairs into an output, where the query, keys, values, and output are all vectors. The query finds matches using keys, and values are used in the result. The output comes from the mapping of these vectors.

**Quote:** “The output is computed as a weighted sum 3 Scaled Dot-Product Attention Multi-Head Attention Figure 2: (left) Scaled Dot-Product Attention. (right) Multi-Head Attention consists of several attention layers running in parallel. of the values, where the weight assigned to each value is computed by a compatibility function of the query with the corresponding key.” (found in the paper)

**True and helpful?** Yes, though it adds little.

### 3. Equation as text (arXiv 1706.03762, page 4, 3.3 s, and 4.1 s with the source)

**Passage:** Attention(Q,K,V) = softmax(QKT √dk )V (1)

**Meanings:** Attention(Q,K,V) = softmax(QKT √dk )V (1) = the formula for computing attention; Q = query matrix; K = key matrix; V = value matrix; softmax = function that turns numbers into probabilities

**Explanation:** The authors describe a method called "Scaled Dot-Product Attention" (a way to find how much each item matters to another). They say the input includes queries, keys, and values, all with sizes dk and dv. They say they compute dot products of queries with all keys, divide each by √dk, and apply a softmax function to get weights for the values, then use those weights to make the output.

**Quote:** “We compute the dot products of the query with all keys, divide each by √dk, and apply a softmax function to obtain the weights on the values.” (found in the paper)

**True and helpful?** Yes.

### 4. Equation as a picture (arXiv 1706.03762, page 4, 3.6 s, and 4.3 s with the source)

**Passage:** Attention(Q,K,V) = softmax(QKT √dk )V (1)

**Meanings:** Attention(Q,K,V) = softmax(QKT √dk )V (1) = formula for attention; softmax = function that gives weights; Q = matrix of queries; K = matrix of keys; V = matrix of values; dk = dimension of keys

**Explanation:** The PASSAGE says that attention uses queries, keys, and values. It makes dot products of queries with all keys, divides each by the square root of keys' size, and uses a softmax function to get weights on values. The authors use a matrix of queries, a matrix of keys, and a matrix of values. They make a matrix of outputs by multiplying the weights by values.

**Quote:** “We compute the dot products of the query with all keys, divide each by √dk, and apply a softmax function to obtain the weights on the values.” (found in the paper)

**True and helpful?** Yes.

### 5. Results (arXiv 1512.03385, page 1, 3.4 s, and 4.2 s with the source)

**Passage:** When deeper networks are able to start converging, a degradation problem has been exposed: with the network depth increasing, accuracy gets saturated (which might be unsurprising) and then degrades rapidly. Unexpectedly, such degradation is not caused by overfitting, and adding more layers to a suitably deep model leads to higher training error, as reported in [11, 42] and thoroughly verified by

**Meanings:** degradation problem = performance drop as layers grow; training error = mistake rate during learning

**Explanation:** When deeper networks begin to settle, a drop in performance [degradation problem] has been found: as the network gets deeper, accuracy stops improving and then falls fast. This drop is not due to overfitting, and adding more layers to a deep model leads to a higher mistake rate [training error], as shown in [11, 42] and confirmed by the authors.

**Quote:** “The degradation (of training accuracy) indicates that not all systems are similarly easy to optimize.” (found in the paper)

**True and helpful?** Yes.

### 6. Limitation, hedged (arXiv 2005.14165, page 34, 2.7 s, and 3.5 s with the source)

**Passage:** A limitation, or at least uncertainty, associated with few-shot learning in GPT-3 is ambiguity about whether few-shot learning actually learns new tasks “from scratch” at inference time, or if it simply recognizes and identifies tasks that it has learned during training.

**Meanings:** few-shot learning = learning new tasks with only a few examples

**Explanation:** The limitation is that few-shot learning [learning new tasks with only a few examples] in GPT-3 creates doubt about whether it learns new tasks from scratch when it is used later, or if it just finds and labels tasks it already learned during training. The authors do not know clearly which one happens.

**Quote:** “For all tasks, GPT-3 is applied without any gradient updates or fine-tuning, with tasks and few-shot demonstrations specified purely via text interaction with the model.” (found in the paper)

**True and helpful?** Yes.

### 7. Physics, results (arXiv 1602.03837, page 1, 3.8 s, and 4.6 s with the source)

**Passage:** The signal was observed with a matched-filter signal-to-noise ratio of 24 and a false alarm rate estimated to be less than 1 event per 203 000 years, equivalent to a significance greater

**Meanings:** matched-filter = a method to find signals in data by comparing them to a template; signal-to-noise ratio = a measure of how strong a signal is compared to random noise; false alarm rate = the chance of detecting a signal when none exists; significance = how reliable a signal is

**Explanation:** The signal was found using a matched-filter [a method to find signals in data by comparing them to a template]. The signal had a signal-to-noise ratio [a measure of how strong a signal is compared to random noise] of 24. The false alarm rate [the chance of detecting a signal when none exists] was estimated to be less than 1 event per 203 000 years.

**Quote:** “The signal was observed with a matched-filter signal-to-noise ratio of 24 and a false alarm rate estimated to be less than 1 event per 203 000 years, equivalent to a significance greater than 5.1σ.” (found in the paper)

**True and helpful?** Yes.

### 8. Economics, abstract (arXiv 2111.13692, page 1, 2.1 s, and 2.8 s with the source)

**Passage:** Sectoral minimum wages lead to negative employment effects in slightly concentrated or more competitive labor markets. This effect weakens with increasing concentration and, ultimately, becomes positive in highly concentrated or monopsonistic markets.

**Meanings:** labor market concentration = level of market control by few firms

**Explanation:** Sectoral minimum wages cause negative employment effects in slightly concentrated or more competitive labor markets. The effect gets weaker as market concentration increases and becomes positive in highly concentrated or monopsonistic markets. The authors say market concentration means the level of market control by few firms.

**Quote:** “This effect weakens with increasing concentration and, ultimately, becomes positive in highly concentrated or monopsonistic markets.” (only the passage itself)

**True and helpful?** **No.** True, but hardly plainer than the passage; "concentration" is left to a last sentence.

### 9. Epidemiology (arXiv 2202.13477, page 2, 2.2 s, and 3.0 s with the source)

**Passage:** One then speaks of a “high tail risks” due to an uncomfortable combination of the large size and impact of an expected event with its estimated small likelihood.

**Meanings:** high tail risks = events with large impact but small chance

**Explanation:** The authors talk about high tail risks because of a big event with a small chance and a large effect. The event has a small chance [the likelihood of something happening] but can cause a major result.

**Quote:** “Rare chains of micro-scale fluctuations may occasionally get heftily magnified into large erratic outbreaks.” (found in the paper)

**True and helpful?** Yes.

### 10. Computer vision, dense terms (arXiv 2010.11929, page 4, 4.2 s, and 5.0 s with the source)

**Passage:** In CNNs, locality, two-dimensional neighborhood structure, and translation equivariance are baked into each layer throughout the whole model. In ViT, only MLP layers are local and translationally equivariant, while the self-attention layers are global.

**Meanings:** locality = the idea that each part of a layer only looks at nearby parts; two-dimensional neighborhood structure = the pattern where each element depends on nearby elements in a grid; translation equivariance = the property where changes in position don't change the output much; self-attention = a method where layers look at the whole input at once; MLP = a type of layer with two layers and a non-linearity

**Explanation:** In CNNs, the idea that each part of a layer only looks at nearby parts, the pattern where each element depends on nearby elements in a grid, and the property where changes in position don't change the output much are built into every layer across the whole model. In ViT, only the MLP layers are local and translation equivariant, while the self-attention layers are global. The self-attention layers look at the whole input at once.

**Quote:** “We note that Vision Transformer has much less image-specific inductive bias than CNNs.” (found in the paper)

**True and helpful?** **No.** Translation equivariance is defined wrongly: the output moves with the input, it does not stay the same.

### 11. Algorithm step (arXiv 1412.6980, page 2, 2.8 s, and 3.6 s with the source)

**Passage:** However, these moving averages are initialized as (vectors of) 0’s, leading to moment estimates that are biased towards zero, especially during the initial timesteps, and especially when the decay rates are small (i.e. the βs are close to 1).

**Meanings:** 

**Explanation:** The authors start the moving averages as all zeros, which makes the early results less accurate, especially at the beginning and when the decay rates are close to 1. The bias is worse when the decay rates are small.

**Quote:** “The good news is that this initialization bias can be easily counteracted, resulting in bias-corrected estimates mt and vt.” (found in the paper)

**True and helpful?** Yes.

### 12. Unseen: hypothesis (arXiv 1512.03385, page 2, 1.7 s, and 2.5 s with the source)

**Passage:** We hypothesize that it is easier to optimize the residual mapping than to optimize the original, unreferenced mapping.

**Meanings:** residual mapping = the extra change added to the original signal

**Explanation:** The authors think it is easier to fix the leftover change [residual mapping] than to fix the first signal [original, unreferenced mapping].

**Quote:** “Instead of hoping each few stacked layers directly fit a desired underlying mapping, we explicitly let these layers fit a residual mapping.” (found in the paper)

**True and helpful?** **No.** "Fix the first signal" is not what the residual or the original mapping is.

### 13. Unseen: results (arXiv 2001.08361, page 1, 2.4 s, and 3.1 s with the source)

**Passage:** The loss scales as a power-law with model size, dataset size, and the amount of compute used for training, with some trends spanning more than seven orders of magnitude. Other architectural details such as network width or depth have minimal effects within a wide range.

**Meanings:** loss = measure of how wrong predictions are; power-law = pattern where growth depends on a ratio; model size = amount of computing power the model uses; dataset size = amount of data the model learns from; architectural details = design features of the model structure.

**Explanation:** The loss grows faster as the model size, dataset size, and compute used for training increase, with changes spanning more than seven orders of magnitude. Architectural details like network width or depth have little change within a wide range.

**Quote:** “The loss scales as a power-law with model size, dataset size, and the amount of compute used for training, with some trends spanning more than seven orders of magnitude.” (only the passage itself)

**True and helpful?** **No. False:** the loss falls as models, data and compute grow; this says that it grows. It reads as confidently as the right ones.

### 14. Unseen: limitation (arXiv 2103.00020, page 18, 1.8 s, and 2.7 s with the source)

**Passage:** On datasets with training splits, the performance of zeroshot CLIP is on average competitive with the simple su-

**Meanings:** zeroshot = performance without any training; CLIP = model using language to learn visual tasks

**Explanation:** On datasets with training splits, the performance of zeroshot CLIP is on average competitive with the simple su-CLIP.  
The performance of zeroshot CLIP is compared to the simple su-CLIP.  
The comparison is made on datasets with training splits.

**Quote:** “Importantly, Kolesnikov et al. (2019) also compared the alternative de-duplication strategy discussed in the introduction to this section with the approach we settled on and observed little difference between the two approaches.” (found in the paper)

**True and helpful?** **No**, but the test is at fault: the passage was cut off in the middle of a word at the end of a column.

### 15. Unseen: epidemiology (arXiv 2004.03934, page 1, 2.5 s, and 3.2 s with the source)

**Passage:** We find that not all kernels are able to push the epidemic dynamics below the epidemic threshold, with some containment measures only able to reduce the rate of the exponential growth of newly infected individuals.

**Meanings:** epidemic threshold = the level below which the outbreak cannot grow; exponential growth = rapid increase in cases over time; kernel = pattern of change over time that affects infection spread

**Explanation:** Some kernels cannot bring the outbreak down below the epidemic threshold, where the spread stops. Some actions only slow the speed of how fast new infections rise.

**Quote:** “We consider a wide range of temporal kernels for eﬀective infectivity and we investigate the eﬀect of the considered containment measures.” (found in the paper)

**True and helpful?** Yes.

### 16. Unseen: equation (arXiv 1412.6980, page 2, 2.3 s, and 2.9 s with the source)

**Passage:** mt ←β1·mt−1 + (1−β1)·gt (Update biased first moment estimate)

**Meanings:** mt = biased first moment estimate; β1 = exponential decay rate for first moment estimate; gt = gradient w.r.t. stochastic objective at timestep t

**Explanation:** The authors use a formula to update a biased first moment estimate [a value based on the first average of data]. They multiply the estimate by β1 and add a part with (1−β1) times the gradient [the change in the goal over time]. The result is the new estimate.

**Quote:** “We introduce Adam, an algorithm for first-order gradient-based optimization of stochastic objective functions, based on adaptive estimates of lower-order moments.” (found in the paper)

**True and helpful?** Yes. (With the earlier wording it swapped the two factors.)

### 17. Unseen: footnote with mathematics (arXiv 1706.03762, page 4, 2.0 s, and 2.7 s with the source)

**Passage:** To illustrate why the dot products get large, assume that the components of q and k are independent random variables with mean 0 and variance 1. Then their dot product, q· k= dk i=1 qiki, has mean 0 and variance dk.

**Meanings:** q· k = dot product of vectors q and k; dk = dimension of keys and values

**Explanation:** The authors say that the dot product of vectors q and k gets large when the parts of q and k are random and have a mean of 0 and a variance of 1. The dot product, q·k, has a mean of 0 and a variance of dk, where dk is the dimension of keys and values.

**Quote:** “We suspect that for large values of dk, the dot products grow large in magnitude, pushing the softmax function into regions where it has extremely small gradients 4.” (found in the paper)

**True and helpful?** Yes, just.

### 18. Unseen: economics, theory (arXiv 2111.13692, page 2, 2.0 s, and 2.1 s with the source)

**Passage:** When commanding monopsony power, firms mark down wages below workers’ marginal productivity. In such a setting, an adequate minimum wage can counteract monopsony power without having adverse consequences on employment.

**Meanings:** monopsony power = firm's ability to set wages alone; marginal productivity = value of work done per worker

**Explanation:** When firms have monopsony power (the firm's ability to set wages alone), they set wages below workers’ marginal productivity (the value of work done per worker). An adequate minimum wage can stop this without worse effects on jobs.

**Quote:** – (none given)

**True and helpful?** Yes.

### 19. Unseen: astronomy (arXiv 1602.03837, page 1, 2.2 s, and 3.0 s with the source)

**Passage:** Einstein understood that gravitational-wave amplitudes would be remarkably small; moreover, until the Chapel Hill conference in 1957 there was significant debate about the physical reality of gravitational waves [3].

**Meanings:** gravitational waves = ripples in space caused by moving masses

**Explanation:** Einstein knew that gravitational-wave amplitudes [the size of the ripples in space] would be very small. The authors say there was much debate about whether gravitational waves [ripples in space caused by moving masses] were real until the Chapel Hill conference in 1957.

**Quote:** “INTRODUCTION In 1916, the year after the final formulation of the field equations of general relativity, Albert Einstein predicted the existence of gravitational waves.” (found in the paper)

**True and helpful?** Yes.

### 20. Final: neuroscience, hedged (arXiv 2304.02873, page 1, 3.2 s, and 4.0 s with the source)

**Passage:** We first review the possibility that slow waves during NREM sleep contribute to memory selection by using sequential firing patterns and the existence of up and down states.

**Meanings:** slow waves = rhythmic brain activity during sleep; NREM = non-rapid eye movement sleep phase; up and down states = brain patterns of high and low activity.

**Explanation:** The authors look at whether slow waves (rhythmic brain activity during sleep) help with memory by using repeating firing patterns and the presence of up and down states (brain patterns of high and low activity). They examine these features during NREM sleep (non-rapid eye movement sleep phase).

**Quote:** “We first review the possibility that slow waves during NREM sleep contribute to memory selection by using sequential firing patterns and the existence of up and down states.” (only the passage itself)

**True and helpful?** Yes, and the hedge is kept.

### 21. Final: economics (arXiv 2108.13356, page 1, 2.0 s, and 2.1 s with the source)

**Passage:** Thirdly, remote work is polarised along the skill axis: workers with in-demand skills attract profitable jobs, while othersfaceintensecompetitionandobtainlowwages.

**Meanings:** skill axis = the line dividing jobs by worker abilities

**Explanation:** Remote work separates jobs by worker abilities: workers with in-demand skills get good jobs, while others face intense competition and get low wages. The separation happens along the skill axis (the line dividing jobs by worker abilities). The authors say this happens.

**Quote:** – (none given)

**True and helpful?** Yes, with a needless last sentence.

### 22. Final: theory (arXiv 1406.2661, page 1, 2.0 s, and 2.7 s with the source)

**Passage:** In the space of arbitrary functions Gand D, a unique solution exists, with Grecovering the training data distribution and Dequal to 1 2 everywhere.

**Meanings:** G = the generative model that captures data distribution; D = the discriminative model that estimates probability of origin

**Explanation:** In the world of random functions Gand, one outcome is unique, where Grecovering the training data distribution and Dequal to 1 2 everywhere.  
The generative model that captures data distribution and the discriminative model that estimates probability of origin.

**Quote:** “We propose a new framework for estimating generative models via an adversarial process, in which we simultaneously train two models: a generative model G that captures the data distribution, and a discriminative model D that estimates the probability that a sample came from the training data rather than G.” (found in the paper)

**True and helpful?** **No.** Garbled. The PDF runs some words together, and the model copies that.

### 23. Final: equation as a picture (arXiv 1406.2661, page 3, 5.4 s, and 6.2 s with the source)

**Passage:** min G max D V(D,G) = Ex∼pdata(x)[log D(x)] + Ez∼pz (z)[log(1−D(G(z)))]. (1)

**Meanings:** min G max D = a game where G tries to win and D tries to win; Ex∼pdata(x) = expected value from real data points; Ez∼pz (z) = expected value from generated noise points; pz(z) = prior distribution of input noise

**Explanation:** The authors set up a game where a mapping G (a function made of layers) tries to cut down log(1−D(G(z))) while another mapping D (a function that gives a single number) tries to raise Ex∼pdata(x)[log D(x)] + Ez∼pz (z)[log(1−D(G(z)))]. The game uses a value function V(D,G) where G tries to cut down log(1−D(G(z))) and D tries to raise Ex∼pdata(x)[log D(x)]. The authors do not say if G or D wins.

**Quote:** “We propose a new framework for estimating generative models via an adversarial process, in which we simultaneously train two models: a generative model G that captures the data distribution, and a discriminative model D that estimates the probability that a sample came from the training data rather than G.” (found in the paper)

**True and helpful?** **No.** It reads the symbols back and does not say what the formula is for.

### 24. Final: statistics, limitation (arXiv 0706.1062, page 1, 3.3 s, and 4.1 s with the source)

**Passage:** Commonly used methods for analyzing power-law data, such as least-squares fitting, can produce substantially inaccurate estimates of parameters for power-law distributions, and even in cases where such methods return accurate answers they are still unsatisfactory because they give no indication of whether the data obey a power law at all.

**Meanings:** least-squares fitting = a method to find best-fit values by minimizing errors; power-law distributions = patterns where some values are extremely common while very large ones are rare.

**Explanation:** Common methods like least-squares fitting (a way to find best-fit values by minimizing errors) can make estimates of parameters for power-law distributions (patterns where some values are extremely common while very large ones are rare) much less accurate. Even when these methods give correct results, the authors say they are still not good because they do not show whether the data follow a power law. The authors say these methods do not tell if the data fit a power law.

**Quote:** “Commonly used methods for analyzing power-law data, such as least-squares fitting, can produce substantially inaccurate estimates of parameters for power-law distributions, and even in cases where such methods return accurate answers they are still unsatisfactory because they give no indication of whether the data obey a power law at all.” (only the passage itself)

**True and helpful?** Yes, but wordy.

### 25. Final: dense mathematics (arXiv 1312.6114, page 1, 2.1 s, and 2.8 s with the source)

**Passage:** Unfortunately, the common mean-field approach requires analytical solutions of expectations w.r.t. the approximate posterior, which are also intractable in the general case.

**Meanings:** mean-field = simplified assumption where variables are averaged; approximate posterior = simplified version of the complex probability distribution

**Explanation:** The common mean-field approach needs exact calculations of expected values using the approximate posterior, which cannot be done in most cases. The expected values are based on the approximate posterior [a simplified version of the complex probability distribution]. The calculations are also hard to find in general.

**Quote:** “The variational Bayesian (VB) approach involves the optimization of an approximation to the intractable posterior.” (found in the paper)

**True and helpful?** Yes.

### 26. Final: definition (arXiv 1810.04805, page 1, 3.4 s, and 4.2 s with the source)

**Passage:** Unlike recent language representation models (Peters et al., 2018a; Radford et al., 2018), BERT is designed to pretrain deep bidirectional representations from unlabeled text by jointly conditioning on both left and right context in all layers.

**Meanings:** BERT = new language model for understanding text; bidirectional = looking at both left and right context at once; pretrain = training a model on large text without labels; representations = how text is stored and understood in the model; layers = parts of the model that process information step by step

**Explanation:** BERT is built to train deep bidirectional representations [how text is stored and understood in the model] from unlabeled text [training a model on large text without labels] by using both left and right context [looking at both left and right context at once] in every layer [parts of the model that process information step by step]. This is different from recent language representation models [new language model for understanding text].

**Quote:** “Unlike recent language representation models (Peters et al., 2018a; Radford et al., 2018), BERT is designed to pretrain deep bidirectional representations from unlabeled text by jointly conditioning on both left and right context in all layers.” (only the passage itself)

**True and helpful?** **No.** Definitions are attached to the wrong words ("unlabeled text [training a model on large text without labels]").

### 27. Final: results (arXiv 2107.03374, page 1, 2.3 s, and 3.1 s with the source)

**Passage:** On HumanEval, a new evaluation set we release to measure functional correctness for synthesizing programs from docstrings, our model solves 28.8% of the problems, while GPT-3 solves 0% and GPT-J solves 11.4%.

**Meanings:** HumanEval = a test set to check if code matches descriptions; GPT-3 = a language model that failed all tests; GPT-J = another model that did better than GPT-3

**Explanation:** The model solves 28.8% of the problems on HumanEval (a test set to check if code matches descriptions), while GPT-3 solves 0% and GPT-J solves 11.4%.

**Quote:** “On HumanEval, a new evaluation set we release to measure functional correctness for synthesizing programs from docstrings, our model solves 28.8% of the problems, while GPT-3 solves 0% and GPT-J solves 11.4%.” (only the passage itself)

**True and helpful?** Yes.

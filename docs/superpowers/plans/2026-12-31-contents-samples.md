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

# Lines written by Gemini

`scripts/contents-sections.sh --lines FILE…` asks as the app does. The instructions were written on 1406.2661 and 2202.07171. Then these
five were chosen and asked once, and each line was compared with its section.

**105 of 110 lines are true and tell something. None says the opposite of its section.** The plan asked for 9 in 10.

| Paper | Pages | Lines | Seconds | Tokens sent, thought, answered | Cost |
| --- | --- | --- | --- | --- | --- |
| 2304.02873, sleep and memory | 18 | 8 | 13.5 | 4,497, 1,549, 343 | 2.1 cents |
| 1602.03837, gravitational waves | 16 | 10 | 10.8 | 8,243, 859, 444 | 2.2 cents |
| 1810.04805, BERT | 16 | 24 of 25 | 23.8 | 13,832, 2,562, 1,169 | 4.9 cents |
| 2005.14165, GPT-3 | 75 | 31 of 32 | 26.2 | 55,055, 3,140, 1,437 | 11.7 cents |
| 2612.37441, energy news | 81 | 37 of 38 | 55.3 | 50,790, 7,208, 1,672 | 14.3 cents |

The cost is in US cents, from the measured tokens at the prices from 1 January 2027 ($1.50 and $7.50 for a million). Until then it is half
that. All five were asked at the same time, so one alone may be faster. With less thought (`low`) an answer took 3 to 5 seconds, but
mixed facts up ("avoid Markov chains and sharp mode blurring"), so it is `medium`. The app gives up after 180 seconds.

The five that fall short:

- 2005.14165, 3.2: says GPT-3 "matches" closed-book results on two data sets, where the paper says "approaches".
- 2304.02873, "Slow waves selectively consolidate memory…": says as a fact what the models suggest.
- 1810.04805, A and B, and 2005.14165, D: say only what is there.

Three sections got no line, as the line had a number in a form that its section doesn't.

### 1602.03837.pdf

16 pages, 10 sections asked for, 10 lines. 10.8 s; tokens: 8243 sent, 859 thought, 444 answered. 

- **I. INTRODUCTION** LIGO has directly detected gravitational waves from a merging binary black hole system, confirming predictions of general relativity. (18)
- **II. OBSERVATION** Two LIGO detectors observed GW150914, a signal whose rising frequency and amplitude indicate two coalescing black holes. (17)
- **III. DETECTORS** Advanced LIGO uses modified Michelson interferometers with optical recycling cavities and seismic isolation to achieve high strain sensitivity. (18)
- **IV. DETECTOR VALIDATION** Environmental sensors and instrumental tests showed no disturbances capable of producing the GW150914 signal in the detectors. (17)
- **V. SEARCHES** Two independent search pipelines use time-shifted data to estimate noise backgrounds and assess candidate gravitational-wave significance. (16)
  - **A. Generic transient search** A model-independent transient search detected GW150914 with a false alarm rate below one in 22 500 years. (17)
  - **B. Binary coalescence search** A matched-filter template search detected GW150914 with a significance greater than 5.1 standard deviations. (14)
- **VI. SOURCE DISCUSSION** Parameter analysis reveals two merging black holes, confirms general relativity, and estimates local binary merger rates. (16)
- **VII. OUTLOOK** Detector commissioning and additional global observatories will triple signal-to-noise ratios and improve source localization. (14)
- **VIII. CONCLUSION** LIGO achieved the first direct detection of gravitational waves and confirmed the merger of two stellar-mass black holes. (18)
- **ACKNOWLEDGMENTS** –

### 1810.04805.pdf

16 pages, 25 sections asked for, 24 lines. 23.8 s; tokens: 13832 sent, 2562 thought, 1169 answered. 

- **Abstract** BERT pre-trains deep bidirectional representations from unlabeled text, achieving state-of-the-art results across eleven natural language processing tasks. (17)
- **1 Introduction** Masked language models and next sentence prediction enable deep bidirectional pre-training that improves downstream performance across eleven tasks. (18)
- **2 Related Work** Existing language representation approaches include feature-based methods like word embeddings and ELMo, unsupervised fine-tuning, and supervised transfer learning. (18)
- **3 BERT** BERT pre-trains bidirectional representations using masked tokens and sentence prediction, then fine-tunes all parameters for downstream tasks. (17)
  - **3.1 Pre-training BERT** Unlabeled document text trains the model by predicting randomly masked tokens and whether two sentences follow each other. (18)
  - **3.2 Fine-tuning BERT** Swapping task-specific inputs and outputs allows fast, end-to-end fine-tuning of all pre-trained parameters on single texts or pairs. (18)
- **4 Experiments** Fine-tuning BERT sets new state-of-the-art performance across GLUE language understanding, SQuAD question answering, and SWAG common-sense inference benchmarks. (18)
  - **4.1 GLUE** Both BERT sizes substantially outperform prior systems across all GLUE benchmark tasks, with BERTLARGE achieving an 80.5 leaderboard score. (19)
  - **4.2 SQuAD v1.1** Single and ensembled BERT models outperform previous systems on SQuAD 1.1, reaching up to 93.2 Test F1. (17)
  - **4.3 SQuAD v2.0** Extending answer spans to include unanswerable questions achieves a 5.1 point F1 improvement over the previous best system. (18)
  - **4.4 SWAG** BERTLARGE outperforms earlier baselines and OpenAI GPT by 8.3% on the SWAG commonsense sentence completion benchmark. (16)
- **5 Ablation Studies** Bidirectionality, sentence prediction tasks, and larger model sizes consistently improve performance, while feature extraction also remains effective. (17)
  - **5.1 Effect of Pre-training Tasks** Bidirectional masked pre-training and next sentence prediction substantially outperform unidirectional left-to-right models across downstream evaluation tasks. (16)
  - **5.2 Effect of Model Size** Scaling to larger model sizes consistently improves downstream task accuracy, even for tasks with very little training data. (18)
  - **5.3 Feature-based Approach with BERT** Concatenating features from the top four layers without fine-tuning achieves competitive named entity recognition results near fine-tuning performance. (18)
- **6 Conclusion** Generalizing pre-training to deep bidirectional architectures allows a single pre-trained model to successfully tackle diverse language tasks. (17)
- **References** –
- **A Additional Details for BERT** Implementation details, hyperparameter ranges, pre-training examples, architectural comparisons with earlier models, and task adaptations are specified. (16)
  - **A.1 Illustration of the Pre-training Tasks** Examples demonstrate the token replacement probabilities for masked language modeling alongside positive and negative next sentence prediction pairs. (18)
  - **A.2 Pre-training Procedure** Training runs for 1,000,000 steps on Cloud TPUs, first using shorter sequences to speed up computation. (16)
  - **A.3 Fine-tuning Procedure** Downstream fine-tuning works well across small ranges of learning rates, batch sizes, and epochs, especially for large datasets. (18)
  - **A.4 Comparison of BERT, ELMo ,and OpenAI GPT** Pre-training bidirectionality and two training tasks account for most performance gains over unidirectional models like OpenAI GPT. (17)
- **B Detailed Experimental Setup** Nine natural language understanding benchmarks in GLUE provide varied classification and sentence-relationship evaluation datasets. (14)
- **C Additional Ablation Studies** Fine-tuning accuracy improves with more pre-training steps, while downstream fine-tuning remains robust across different input token masking ratios. (18)
  - **C.1 Effect of Number of Training Steps** **LEFT OUT**
  - **C.2 Ablation for Different Masking Procedures** Fine-tuning proves robust across different token masking mixtures, whereas feature-based models degrade if only masked tokens are used. (18)

### 2005.14165.pdf

75 pages, 32 sections asked for, 31 lines. 26.2 s; tokens: 55055 sent, 3140 thought, 1437 answered. 

- **1 Introduction** Scaling GPT-3 to 175 billion parameters improves in-context learning without fine-tuning across dozens of natural language processing tasks. (18)
- **2 Approach** Evaluating models across zero-shot, one-shot, and few-shot conditions eliminates the need for gradient updates during downstream task adaptation. (18)
  - **2.1 Model and Architectures** Eight transformer models ranging from 125 million to 175 billion parameters employ alternating dense and locally banded sparse attention. (19)
  - **2.2 Training Dataset** Filtered Common Crawl mixed with curated books, WebText2, and Wikipedia provides 300 billion tokens for pre-training. (16)
  - **2.3 Training Process** Model parallelism across layers and matrix multiplies enables training larger models with bigger batch sizes on GPU clusters. (18)
  - **2.4 Evaluation** Few-shot prompting feeds examples into context without weight updates, evaluating multiple choice by probability and generation by beam search. (19)
- **3 Results** Cross-entropy validation loss scales as a smooth power-law over compute across eight model sizes, driving widespread task improvements. (18)
  - **3.1 Language Modeling, Cloze, and Completion Tasks** GPT-3 sets state-of-the-art results on Penn Tree Bank and LAMBADA, while performing competitively on HellaSwag and StoryCloze. (17)
  - **3.2 Closed Book Question Answering** TriviaQA few-shot performance beats fine-tuned open-domain models, while WebQuestions and Natural Questions match closed-book benchmarks without task-specific tuning. (18)
  - **3.3 Translation** Translating into English outperforms prior unsupervised methods by 5 BLEU, but translating from English remains weaker. (16)
  - **3.4 Winograd-Style Tasks** GPT-3 reaches 88.6% on Winograd and gains significant accuracy from in-context examples on the harder Winogrande benchmark. (17)
  - **3.5 Common Sense Reasoning** Physical commonsense scores surpass prior baselines on PIQA, but ARC and OpenBookQA show mixed, smaller gains. (16)
  - **3.6 Reading Comprehension** Performance approaches human levels on conversational questions in CoQA but lags far behind state-of-the-art on QuAC and RACE. (18)
  - **3.7 SuperGLUE** Showing 32 context examples allows GPT-3 to beat a fine-tuned BERT-Large across the aggregated SuperGLUE benchmark. (16)
  - **3.8 NLI** Natural language inference remains difficult for all models, though the largest model shows early progress on adversarial benchmarks. (18)
  - **3.9 Synthetic and Qualitative Tasks** The largest model solves multi-digit arithmetic, manipulates scrambled words, generates convincing news articles, and applies newly defined words. (18)
- **4 Measuring and Preventing Memorization Of Benchmarks** Evaluating on cleaned benchmark subsets reveals that training data contamination has a negligible impact on most test results. (18)
- **5 Limitations** Autoregressive language models lack bidirectional context, show poor pre-training sample efficiency, and struggle with semantic repetition and comparison tasks. (19)
- **6 Broader Impacts** Large language models enable useful text generation but introduce significant risks regarding malicious misuse, social bias, and energy consumption. (19)
  - **6.1 Misuse of Language Models** Falling barriers to high-quality text generation could aid misinformation and phishing, though current systems remain unreliable without human supervision. (19)
  - **6.2 Fairness, Bias, and Representation** Model outputs reflect internet training biases, showing male occupational associations, negative sentiment toward Black demographics, and religious stereotypes. (18)
  - **6.3 Energy Usage** Pre-training 175 billion parameters uses thousands of petaflop-days, but generation consumes only 0.4 kilowatt-hours per 100 pages. (17)
- **7 Related Work** Prior work scaled model size, compute, or training tasks, whereas this research explores massive scale for in-context meta-learning. (18)
- **8 Conclusion** A 175 billion parameter model achieves strong task and generation performance without fine-tuning, demonstrating the power of scaling. (18)
- **A Details of Common Crawl Filtering** Classifier filtering and fuzzy MinHash deduplication select higher-quality text and reduce Common Crawl size by 10 percent. (17)
- **B Details of Model Training** Training uses the Adam optimizer with cosine learning rate decay and linear batch size warmup across 2048-token sequences. (18)
- **C Details of Test Set Contamination Studies** Conservative 13-gram overlap searches identify dirty benchmark examples, confirming that removing potential test leakage rarely alters evaluation scores. (18)
- **D Total Compute Used to Train Language Models** Calculating floating-point operations across forward and backward passes reveals compute requirements for eight transformer models and existing baselines. (18)
- **E Human Quality Assessment of Synthetic News Articles** **LEFT OUT**
- **F Additional Samples from GPT-3** Conditioning prompts allow the model to compose original poetry imitating the style of Wallace Stevens without additional fine-tuning. (18)
- **G Details of Task Phrasing and Specifications** Exact text templates and multiple-choice question prompts structure inputs for all evaluation benchmarks. (13)
- **H Results on All Tasks for All Model Sizes** Comprehensive score tables demonstrate consistent performance gains across all model sizes, task categories, and zero- to few-shot settings. (18)

### 2304.02873.pdf

18 pages, 8 sections asked for, 8 lines. 13.5 s; tokens: 4497 sent, 1549 thought, 343 answered. 

- **Abstract** Sleep may selectively consolidate memories through slow waves in non-rapid eye movement sleep and reorganize memory representations through dreaming. (19)
- **Highlights** Sleep slow waves and dreaming might selectively consolidate memories and shape efficient cortical representations of experiences. (16)
- **Introduction** Non-rapid eye movement and rapid eye movement sleep may synergistically enhance learning by selectively consolidating memories and creating efficient representations. (20)
- **Slow waves selectively consolidate memory within low-dimensional neuronal space** Coherent traveling waves promote sequential replays that strengthen synaptic pathways, prevent catastrophic interference, and discover rewarding shortcuts. (17)
- **Multiple states in slow waves coordinately reorganize memory** Information-maximizing synaptic plasticity differs across slow-wave up and down states, suggesting complementary roles for specific and rapid memory consolidation. (19)
- **Learning representations by dreaming during REM sleep** Synthesized experiences generated during sleep explore global structures and train neural networks using principles akin to generative adversarial learning. (19)
- **Future perspective** High-resolution chronic neural recordings and machine-learning tests can assess how sleep characteristics modify circuits and benefit practical computational tasks. (19)
- **Figure legend** Diagrams illustrate slow-wave replay propagation, state-dependent synaptic plasticity, and adversarial dream-based cortical representation learning. (14)
- **Conflict of interest statement** –
- **Acknowledgments** –
- **References and recommended reading** –

### 2612.37441.pdf

81 pages, 38 sections asked for, 37 lines. 55.3 s; tokens: 50790 sent, 7208 thought, 1672 answered. 

- **Introduction** Energy news content foreshadows future inflation, household inflation expectations, and firms' unit cost expectations beyond observed energy prices. (18)
- **A Noisy Information Framework for Energy News and Expectations** A noisy information model shows that expectations respond to news relevance, information added beyond direct price experience, and perceived persistence. (20)
- **Data and Measurement of the Energy News Content** A newspaper corpus is combined with language models, topic modeling, and survey data to measure energy news and economic expectations. (20)
  - **News Article Corpus** Keyword searches and a language model identify articles where energy prices form the primary subject across 100,000 newspaper texts. (19)
  - **The Energy Inflation Signal** A language model classifies reported energy price pressures into a monthly directional signal that strongly correlates across different model choices. (20)
  - **Reported Persistence of Price Pressure** Language model classifications reveal that energy articles report persistent price pressures more frequently during price surges than during price declines. (20)
  - **Energy News Topics** A topic model estimates nine energy topics, which combine coverage volume with directional scores to track topic-specific inflation pressures. (19)
  - **Household and Firm Expectations Data** Surveys measure household inflation expectations and firms' unit cost expectations over one-year and five-to-ten-year horizons. (15)
- **Expectations and the Energy Inflation Signal** Signal innovations raise inflation and expectations, outpace oil shocks on core inflation, and show amplified effects when framed as persistent. (20)
  - **Aggregate Dynamics** Innovations to the energy inflation signal precede increases in energy and core inflation and household expectations, while consumer sentiment declines. (20)
  - **Historical Contribution to Expectations Dynamics** Signal innovations explain 19% of the 2020 to 2022 rise in household inflation expectations but contribute little in other periods. (20)
  - **An Oil Price Shock in Disguise?** Compared to oil price shocks, the news signal triggers larger core inflation increases and steeper consumer sentiment drops. (18)
  - **Comparing Household and Firm Expectations** Household inflation expectations and firms' unit cost expectations respond similarly to the energy news signal, each peaking within three months. (20)
  - **The Role of Reported Persistence** Persistent energy news sparks substantially larger increases in inflation, household expectations, and firms' long-run unit cost expectations than non-persistent news. (20)
- **Which Energy News Topics Matter for Whom?** Households and firms respond most to electricity news and least to global supply news, with differences across demographics and sectors. (20)
  - **Estimating the Dynamic Responses to Topic Signals** Panel local projections estimate how expectations across 32 household groups and 14 firm sectors jointly respond to nine topic signals. (20)
  - **Household and Firm Responses across Topics** Both households and firms adjust expectations most strongly to electricity news, while responses to retail gasoline fade quickly. (18)
  - **Heterogeneity Across Firms and Households** Expected cost responses vary by firm energy intensity, while inflation expectations differ significantly across household age groups and income levels. (20)
- **Conclusion** Energy news content shapes household and firm expectations similarly, with stronger responses to persistent reporting and less frequently observed prices. (20)
- **Derivation of the Organizing Framework** Step-by-step mathematical derivations show how agents integrate direct prices, news signals, and reported persistence into their inflation and cost forecasts. (20)
  - **Assessing Current Pressure** Bayesian updating combines prior beliefs, direct price observations, and the news signal into an assessment of current price pressure. (19)
  - **From Current Pressure to the Forecast Response** Projecting assessed price pressures forward shows that higher perceived persistence amplifies the expectations response to a directional news signal. (19)
- **Construction of the Energy News Measures** Newspaper texts are filtered, classified for inflation direction and persistence using language models, and categorized into nine topics using topic modeling. (21)
  - **News Article Corpus** **LEFT OUT**
  - **The Energy Inflation Signal** A structured prompt instructs a language model to score reported price pressures, yielding an aggregate series skewed toward upward inflation. (20)
  - **Reported Persistence of Price Pressure** A specialized prompt classifies whether articles frame energy price pressures as lasting beyond a couple of months, supported by verbatim evidence. (21)
  - **Estimation of the News Topic Model** Latent Dirichlet Allocation estimates nine distinct energy topics from article text, capturing shifts in media attention over five decades. (19)
- **Robustness and Validation of the Energy News Measures** Validation tests confirm consistency across alternative language models, rule out look-ahead bias, and verify economic predictability and coherence. (18)
  - **Sensitivity to the Choice of Language Model** Alternative language models yield energy inflation and persistence signals that correlate highly with baseline measures and produce similar economic responses. (20)
  - **A Look-Ahead Bias Check** Comparing models with different training cutoffs confirms that future knowledge does not contaminate the text classifications or predict oil returns. (20)
  - **Predictive Information in the Energy Inflation Signal** The energy inflation signal Granger-causes realized energy inflation, real oil price growth, and household inflation expectations, with no reverse causality. (20)
  - **Economic Coherence of the Persistence Classification** Model estimates confirm that persistent news innovations produce larger subsequent increases in household expectations and energy inflation than non-persistent news. (20)
  - **External Validation against Oil Supply News Surprises** The OPEC topic signal predicts oil supply news surprises on announcement days, whereas topic attention alone lacks predictive power. (19)
- **Robustness of the Empirical Results** Checks confirm that baseline responses withstand alternative ordering, added controls, pre-pandemic samples, alternative energy shocks, and local projection specifications. (19)
  - **Aggregate Dynamics** Dynamic responses remain robust when adding retail energy prices, food inflation, or credit spreads, and when ordering the signal first. (20)
  - **The Energy Inflation Signal and Energy Price Shocks** The energy news signal generates larger core inflation and expectations responses than identified oil supply, gasoline, or natural gas shocks. (20)
  - **Reported Persistence** Estimating the model with the non-persistent component ordered first still yields larger responses to persistent than non-persistent news. (18)
  - **Panel Local Projections: Additional Results** Local projections match vector autoregression estimates, confirm topic rankings across sample periods, and show persistence is distinct from topic composition. (20)

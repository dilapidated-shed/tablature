# Offline harmonic-function feasibility experiment

## Decision

Continue development as an explicitly requested **analysis of a selected
passage**, with an optional declared key and inspectable competing readings.
This experiment supplies useful symbolic explanations without audio, a network
service, learned weights or a large language model. It does not justify automatic
Roman-numeral annotation of every chart or a claim of general musical accuracy.

The implementation is checked Idriç in
[`Harmony.idric`](../chordreader/Harmony.idric). It imports the existing `Music`
and `Key` objects. The source-preserving passage adapter imports `Chart`.
`Reader`, `ManagedCore`, application controls, persistence and Android exports
are unchanged. The prototype is a separate host executable; it has not executed
as DEX/ART or on the physical C67.

The most promising next increment is a small evaluation on varied, independently
annotated real chart excerpts. A later preview should offer “Explain this
passage,” show the assumed key and supporting neighboring chords, permit key
correction, and leave the source untouched. Measure one batched managed call on
the C67 before adding any interaction path. Analysis should follow initial
chart presentation and be cached against exact source plus context; none of
that application behavior is implemented here.

## Concrete result in the requested D-major example

For `D F#m7 F#7 Bm G A7 D` with declared D major, the executed prototype reports:

| Event | Descriptive identity | Contextual reading |
| --- | --- | --- |
| D | I | Tonic candidate under the supplied key |
| F#m7 | iii7 | Diatonic degree; broad harmonic function remains unassigned |
| F#7 | Chromatic III7 | V7/vi supported by its quality and the next written B-minor root |
| Bm | vi | Diatonic degree; this one tonicization does not change the declared key |
| G | IV | Predominant supported by the following A7 |
| A7 | V7 | Dominant supported by its motion to D |
| D | I | Tonic candidate; the preceding pair is an arrival pattern |

“Supported” means that a specific symbolic relation was observed. It is not a
probability or proof of a listener's experience. The engine did not observe
individual voices moving, a melody, duration, accent or phrase performance.
No phrase-end indices were supplied here, so it does not claim a confirmed
cadence or a perfect authentic cadence. See the complete
[`d-major-example.tsv`](results/d-major-example.tsv).

With `D F#7 G D`, the V7/vi reading loses observed target resolution and becomes
an explicitly unresolved candidate. F#m7 does not inherit the applied-dominant
reading merely because its root has the same pitch as F#7.

## Compared evidence layers

All layers use the same symbolic input and the same 24 sounding major/minor key
hypotheses. Written tonic identity is retained separately and selected from
observed tonic-shaped spellings when appropriate. No input chord is respelled.

| Layer | What is added | What it cannot establish |
| --- | --- | --- |
| `pitch` | Per-chord normalized compatibility with each major/natural-minor pitch collection | Event order, cadence, tonicization or a unique relative major/minor tonic |
| `transitions` | Written root intervals, quality-aware dominant/leading-tone arrivals, ii–V and IV–I relations | Observed voice leading, phrase closure or a settled global key from one pair |
| `cadences` | Named arrival patterns and an extra cue from explicitly supplied phrase-end indices | Melody-dependent PAC/IAC distinctions; line breaks are not phrase metadata |
| `local` | Up to eight adjacent events per window, parallel-mode mixture and diminished alternatives, local key rankings | An exact modulation boundary or a mandatory single global explanation |

The pitch baseline is deliberately simple **scale compatibility**, not an
implementation of Krumhansl–Schmuckler correlation. Each unique implied chord
tone scores +1 inside the candidate key signature and -2 outside; multiply by
12 and divide by the chord's tone count. This gives each chord event comparable
weight. A chord symbol supplies neither actual durations nor played voicings.

Transition additions are inspectable heuristics: 18 for dominant arrival at the
candidate tonic, 14 for leading-tone arrival, 7 for diatonic ii–V, 5 for the
implemented major-IV-to-tonic relation, and 3 for an applied dominant reaching a
diatonic target. A supplied phrase ending adds 18 to a compatible named pattern.
These constants were not fitted to a corpus and the repairs did not tune them.

The plausible set retains every key within 12 score units of the best. Ties are
not silently truncated. With no declared context, a single winning key still
remains ambiguous until at least two symbolic tonic-arrival positions support
it. Even then its label is `candidate`. The full output includes all ranks;
the compact ablation table displays only its first four ranked rows.

Local-change candidates require a declared contrasting home, an uninterrupted
window, at least two dominant arrivals, two tonic events and four diatonic
events. Each carries the observed start/end indices and is called
`extended-tonicization-or-modulation-candidate`. Undeclared repeated G7–C does
not generate a key-change report. There is no Viterbi path, key-switch penalty
or automatic replacement of the declared key.

Local-key suggestions do not yet trigger a fresh functional interpretation
under that local key. Event readings and cadence hypotheses still use the
declared home or globally plausible contexts. This missing contextual handoff
is a concrete next inference increment, before any application feature.
The cadence detector currently names dominant, leading-tone, major-IV plagal
and deceptive arrival patterns. Half-cadence detection is absent: H08 tests
only that an ending dominant does not fabricate a tonic arrival.

### An order-sensitive controlled comparison

The independent cases S29 and S30 use exactly the same multiset of chord symbols:

| Sequence | C-major pitch score | C-major score with transitions | Supported event readings with transitions |
| --- | ---: | ---: | ---: |
| C Am Dm G7 C | 60 | 85 | 2 |
| C G7 Dm Am C | 60 | 60 | 0 |

The first layer cannot distinguish the sequences. The ordered layer detects
ii–V and V–I in the first. Both keep global-key uncertainty: a higher score
alone does not make a home key certain. The complete 32-case, four-layer
comparison is [`ablation.tsv`](results/ablation.tsv). Its counts describe output
behavior, not accuracy, recall or calibrated confidence.

## Musical scope and source preservation

The engine distinguishes degree description from functional evidence. Mixture
can retain both borrowing and parallel-mode explanations. Fully diminished
sevenths can retain symmetrical or common-tone readings; the latter is a
candidate because the actual neighboring voices are unavailable. Half-diminished
and fully diminished collections remain distinct. Slash bass is kept separately
from the root: chord-tone inversions, altered fifth inversions, enharmonic bass
spellings and nonchord basses are not collapsed.

Power fifths do not acquire an invented third. Suspensions, additions and
alterations survive descriptive labels. Unsupported tokens remain in an explicit
event sequence and break adjacent transition evidence; they are not deleted to
manufacture a resolution. Unsupported or insufficiently justified function can
remain unassigned while a degree description is still available.

The model covers a conventional major/minor vocabulary. It does not implement
comprehensive blues or modal grammar, tritone substitutions, all extended-chord
conventions, chromatic-mediant interpretation, phrase-level Schenkerian analysis,
or actual voice-leading analysis. Chromatic input outside the rules may receive
only a description, alternatives or abstention. Most altered shapes contribute
symbolic pitch information but are deliberately excluded from the simple
functional matcher. Exotic contradictory modifiers have not been independently
specified; this is not a universal chord-symbol interpreter.

The passage adapter accepts an explicitly selected chord-only passage, including
whitespace, brackets, bars and existing CRLFs. It refuses lyrics, unknown tokens
and repeat instructions instead of guessing event order. Full-chart repeat and
section interpretation is deferred. `ChartAnalysis source` retains the exact
input `Text` with an equality witness; the negative compile fixture proves that
rewritten text cannot be supplied with `Refl`. File input is read-only and no
application save/export path was added or changed.

Admission limits are 512 chord events, 256 characters per symbol, 512 phrase-end
indices and 65,536 characters in a selected passage. These bound the admitted
inference problem, not arbitrary external file acquisition before validation.

## Independent tests and what failed

The development annotator specified 32 synthetic cases before inspecting the
engine. Eight additional cases were withheld from its author until the first
engine had frozen and the development run was recorded. A different researcher
selected the sourced examples and wrote their checks without reading the engine.
These are separate annotation processes, not an external human expert panel.

The two musical excerpts are Joseph Bologne's *Six Concertante Quartets* no. 1,
II, mm. 3–4 (`C7/E F`, with and without the home B-flat context), and the opening
of Duke Ellington's *Mood Indigo* (`Bb C7 Cm7 F7 Bb`). The latter prevents the
engine from inventing an immediate C7–F resolution. A separate common-tone
diminished control is explicitly synthetic. Provenance, original contextual
analyses, licensing and missing musical information are in
[`sources.md`](sources.md).

| Verification | Result |
| --- | --- |
| Development cases | 47 assertions over 32 synthetic progressions |
| Initially withheld cases | 9 assertions over 8 progressions; all passed before repairs |
| Sourced/conceptual checks | 15 assertions, including the two named musical excerpts |
| Independent code-review counterexamples | 7 assertions |
| Passage adapter/preservation | 7 assertions |
| Final behavioral execution | **85 passed, 0 failed** |
| Deliberate source rewrite | Rejected by checked compilation with the expected type mismatch |
| Compiled semantic mutants | All four compiled, then failed their intended assertion |

The initial engine passed 67/69 development, sourced and adapter checks. It lost
relative-key alternatives by truncating tied candidates and promoted the isolated
Bologne pair too strongly as a global key. Its initially withheld cases all
passed. The later independent audit exposed six additional assertion failures:
an undeclared stationary tonic becoming a key change, lost suspended/altered
modifiers, premature enharmonic tonic spelling, altered-fifth inversion, and
tie truncation excluding the source chord's own tonic. The original source is
retained in [the initial branch commit](https://github.com/dilapidated-shed/tablature/commit/265239bf43ab12182cff0bbba87b1cd1b02be025),
and the failure logs are retained in [`attempts/`](attempts/).

The repairs changed evidence handling and representation, not the independent
expectations. Final suite output is in [`qualification.log`](results/qualification.log).
Passing these cases establishes bounded behavior and these rejection boundaries.
After repair they are regression cases; they do not estimate how often real songs
will receive a useful explanation.

The mutation runner makes isolated source copies, verifies exactly one intended
line replacement, compiles each through the checked Idriç compiler and executes
the real suite. A compiler error cannot count as a killed mutant.

| Mutant | Result |
| --- | --- |
| Ignore dominant quality | Rejected for giving F#m7 a secondary-dominant function |
| Skip an unknown intervening event | Rejected for fabricated adjacent resolution |
| Conflate major and ordinary sevenths | Rejected for the wrong chord pitch collection |
| Retain only the first tied key | Rejected for discarding A minor |

See [`mutations.tsv`](results/mutations.tsv), the four retained `.diff` files,
the [per-variant compile and execution receipts](results/mutations/), and the
executable [`mutations.grease`](mutations.grease).

## Computational cost and the C67

These are observed **Linux x86-64 checked Idriç/Chez** medians over five trials,
including symbol parsing, inference and full diagnostic serialization/consumption.
This table supplies **C major as the declared context**, so the local stage
includes its additional local-change window search. Inputs are synthetic repeated
motifs; a changing final event prevents a fixed constant result from substituting
for a benchmark iteration.

| Events | Pitch only | + transitions | + cadence context | + local context |
| ---: | ---: | ---: | ---: | ---: |
| 8 | 0.34 ms | 0.50 ms | 0.50 ms | 3.62 ms |
| 64 | 1.98 ms | 2.97 ms | 3.48 ms | 34.75 ms |
| 256 | 8.78 ms | 13.84 ms | 15.16 ms | 175.14 ms |
| 512 | 18.96 ms | 31.15 ms | 32.75 ms | 356.56 ms |

The 512-event declared-context local range was 323.78–667.65 ms in this run.
Raw samples and integer summaries are retained; these are not device timings or a worst-case
latency guarantee. Separate undeclared-context local medians were 3.13, 23.76,
104.80 and 249.59 ms for the same four sizes. That path computes local key ranks
but deliberately skips the local-change scan. Both benchmarks pass no phrase
metadata. Many phrase indices or unusually many enharmonic aliases can change work.

The inference source is 31,305 bytes at the tested revision. The host executable's
compiled Chez payload is 304,484 bytes, including the CLI, tests and dependencies;
it is not a DEX-size estimate. A separate 80-sample host process peaked at
77,996 KiB RSS with C major declared, including the Chez runtime, test-bearing
executable, allocated results and diagnostics. That is not an Android application
memory increment.

The important fixed sizes are 24 candidate keys and windows of at most eight
events. The full local result retains up to 24 key records per event: 12,288
such records at the 512-event limit, plus chord/readings evidence. Structural
window traversal avoids the initial repeated full-list indexing. Selecting
among written tonic aliases adds an O(N×A) term, where A is the number of
distinct candidate tonic spellings; it is not strictly linear for arbitrary
synthetic spellings. Phrase-end membership also depends on the supplied count.

For the C67, a selected short passage is the justified next performance target.
No model download, audio feature extraction, network call, floating-point profile
correlation or GPU operation is required. Actual DEX/ART lowering, Java-object
allocation, managed-call overhead and device wall time remain unmeasured. The
host results support feasibility; they do not establish a C67 millisecond budget.
Whole-chart inference should not be placed on the UI/startup path on this evidence.

## Executable interface and reproduction

The established `Makefile.idric` now has `harmony-prototype`, `harmony-test`,
`harmony-observations` and `harmony-mutations` targets. The normal `test` target
includes `harmony-test`, so the existing checked-core workflow will execute it
without a second build system. Existing Android packaging remains independent.

Supply an absolute repository directory with Make's `-C`, the pinned compiler
checkout as `IDRIC_REPO`, and the verified host Chez executable as `CHEZ`.
No phone/tablet compilation is required. `harmony-mutations` additionally takes
the verified Grease executable in `GREASE` and a new absolute destination in
`HARMONY_MUTATION_OUTPUT`; an existing destination is refused. The mutation
runner's five positional arguments are documented in its header.

The built `harmony-prototype` executable accepts:

| Arguments | Result |
| --- | --- |
| `--test` | All behavioral assertions; nonzero on any failure |
| `--ablation` | Four evidence layers across the 32 development cases |
| `--benchmark` | Five trials for each of four sizes and four layers |
| `--benchmark-declared` | The same trials with C major declared, including the local-change window search |
| `--analyse local 'D major' - 'D F#m7 F#7 Bm G A7 D'` | Explicit ordered symbols; `-` means absent phrase-end metadata |
| `--analyse local - - 'C Am C Am'` | No declared key; competing key hypotheses remain visible |
| `--chart local 'D major' - ABSOLUTE_PASSAGE_FILE` | Read-only explicitly selected chord-only passage |

Replace `local` with `pitch`, `transitions` or `cadences` to inspect a weaker
layer. Phrase-end metadata is a quoted space-separated list of zero-based event
indices; `-` means unknown. A declared key must be a written major/minor key,
or `-` for unknown. Output is TSV and explicitly labels source events, key ranks,
readings, arrival/cadence patterns, local changes and limitations.

## Exact evidence boundary

Base consumer source:
`34789b0ff818df88526a3d9e2846cd3a5cbe9fbd`, the inspected head of
[dilapidated-shed/tablature PR #12, “Offer opt-in key-aware chord-root spelling without changing saved charts”](https://github.com/dilapidated-shed/tablature/pull/12).
Contract:
[walnut-burgundy/tymoczko PR #5, “Define the bounded written-note and key-spelling contract for ChordReader”](https://github.com/walnut-burgundy/tymoczko/pull/5),
merged commit `b17aed518710099f1e479aa38d5fba268fa3af7f`.

The checked compiler is `isomorphisms/Idric`
`e7e03fdc896d3740c735c603b5fed792e6172d83`. The observed host uses its existing
Chez 10.4.1 runtime and installed base/prelude prefix originating from compiler
checkout `2bce7677f513d711875e978bd6f5ad28b9e54d58`. The prototype adds no native
C compile/link stage and does not use RefC. Exact executable/support hashes are
retained in `results/host-identities.sha256`. Mutation execution uses the observed
native D Grease artifact with SHA-256
`63b99a6a5e25127bd0df326100cd286b4b41c55d7b69ad73ed6546fadd74714c`.

Final engine SHA-256:
`ea496b8d9bf1788851016f7b069989b444b68d7d8b70fcb569c600fe1a2b957b`.
Initial engine SHA-256:
`4607cee32697964c0161f7ca96bbb716c73c083d11d9f2d3e08968e39abb3757`.

Checked compilation, host execution, negative type control, compiled mutations,
ablation and host timing are demonstrated. Android compilation, ART execution,
APK installation, C67 behavior, external expert annotation and broad musical
accuracy are not demonstrated by this experiment.

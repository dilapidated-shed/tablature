# Sources and musical-example boundaries

Reviewed 2026-12-06. The source-derived chord reductions in
[`fixtures/sourced.tsv`](fixtures/sourced.tsv) are separate from the synthetic
suite and from the implementation. They were selected and annotated without
reading the inference implementation. They are a small inspectable set, not a
representative corpus or a measurement of general musical accuracy.

## Musical excerpts

### Bologne: applied dominant with a specified bass

Joseph Bologne, *Six Concertante Quartets*, no. 1, II, measures 3–4:
`C7/E F`. John Peterson and Megan Lavengood's
[“Tonicization,” Examples 1–2](https://viva.pressbooks.pub/openmusictheory/chapter/tonicization/)
in *Open Music Theory* analyzes this as V65/V–V in B-flat major. The surrounding
phrase continues in B-flat. The chapter explicitly contrasts that reading with
V65–I in F major when the pair is considered without the larger context.

The fixtures retain only the chord symbols and declared key, with a separate
variant removing the declaration. They omit notation, melody, duration and
voicing. Therefore they test a possible applied-dominant reading and ambiguity,
not independent recovery of the work's phrase structure. Roman numerals can
report `V7/V` alongside a separate first-inversion bass relation; they need not
encode the inversion twice.

The same passage was also retrieved from the
[OMT copy](https://viva.pressbooks.pub/openmusictheorycopy/chapter/tonicization/).
The canonical chapter was independently opened during integration.

### Ellington: a chromatic chord does not resolve to its presumed target

Megan Lavengood's [“Embellishing Chords,” discussion of Example 3](https://viva.pressbooks.pub/openmusictheory/chapter/jazz-embellishing-chords/)
in *Open Music Theory* prints the opening reduction of Duke Ellington's
*Mood Indigo*: `Bb C7 Cm7 F7 Bb`.

The test's independently stated conditional interpretation is I, unresolved
chromatic C7, ii7, V7, I in B-flat. A possible V/V intention is compatible with
this description, but the next chord after C7 is Cm7: the test must not invent
an observed C7–F resolution. The final three chords support ii7–V7–I. No phrase
boundary is supplied, so a perfect authentic cadence is not established.

The source also presents added chords as optional embellishments. Those
recompositions are not copied into the fixture or attributed to the original
progression. No lyrics, melody, recording, or score image is distributed here.

### Common-tone diminished control

The same chapter distinguishes common-tone diminished-seventh embellishment
from a separate scale-degree harmony. `C Cdim7 C` is our synthetic conceptual
control, not an excerpt from *Mood Indigo*. The test allows common-tone
embellishment and uncertainty; it must not require a secondary leading-tone
interpretation merely because the middle chord is diminished.

## License and attribution of the fixture layer

*Open Music Theory*, copyright 2023 Mark Gotham, Kyle Gullings, Chelsey Hamm,
Bryn Hughes, Brian Jarvis, Megan Lavengood, and John Peterson, is licensed
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), except where
otherwise noted. See its [license statement](https://viva.pressbooks.pub/openmusictheory/front-matter/introduction/).

The source-derived reductions, fixture annotations, and this source note are
offered under CC BY-SA 4.0 with the chapter authors and links above. Changes:
notation reduced to chord-symbol sequences; context deliberately removed in one
variant; new conditional acceptance statements added. This license notice is
confined to the fixture/documentation layer. The source code keeps the
repository's GPLv3-or-later license. No blanket permission for separately
credited embedded performances or third-party media is asserted.

## Methods and interpretation

| Source | What it supplies | Limit on our use |
| --- | --- | --- |
| [music21 `analysis.discrete` implementation](https://music21.org/music21docs/_modules/music21/analysis/discrete.html) | Krumhansl major/minor profiles and duration-weighted pitch histograms; the module carries a BSD notice | Chord-symbol event counts lack observed durations, register, doubling and melody. A raw profile dot product is not normalized Krumhansl–Schmuckler correlation. |
| [Humdrum `keycor` documentation](https://extras.humdrum.org/man/keycor/) | Alternative profiles and examples of neighboring-key confusion | Its published score-corpus results do not measure this chart prototype. |
| [David Temperley, 1999, “What's Key for Key?”](https://online.ucpress.edu/mp/article-abstract/17/1/65/62051/What-s-Key-for-Key-The-Krumhansl-Schmuckler-Key) | Segment-based pitch presence and a penalty for switching keys; discussion of harmony and spelling limitations | Publisher abstract retrieved; full paper not inspected. Our local rules are not a reproduction of that algorithm. |
| [John Peterson, “Introduction to Harmony, Cadences, and Phrase Endings”](https://viva.pressbooks.pub/openmusictheory/chapter/intro-to-harmony/) | Cadence requires phrase closure; PAC additionally depends on root positions and soprano tonic | A chord-only transition supports a cadence-shaped candidate. It cannot prove a PAC or infer an unprovided phrase boundary. |
| [John Peterson, “Extended Tonicization and Modulation to Closely Related Keys”](https://viva.pressbooks.pub/openmusictheory/chapter/extended-tonicization-and-modulation-to-closely-related-keys/) | Sustained new tonic versus temporary tonicization, with intermediate extended tonicizations | A short local key preference is not a proven modulation or an exact boundary. |
| [Brian Jarvis, “Modal Mixture”](https://viva.pressbooks.pub/openmusictheory/chapter/modal-mixture/) | Parallel-mode borrowing can change quality without changing function | A borrowed chord alone does not establish modulation. |

## What the comparison can establish

Order permutations with the same pitch histogram are a controlled way to show
what transition evidence adds. Supplied phrase boundaries can add a distinct
cue; missing boundaries must remain missing. Local windows can expose competing
tonics, with the observed event range attached to the suggestion.

The tests must distinguish a reading being allowed, an exclusive assertion,
and abstention. Passing by emitting every imaginable Roman numeral is not
useful inference. The fixture annotations were authored independently of the
implementation, but they are not an independently recruited expert study or a
held-out real-chart benchmark.

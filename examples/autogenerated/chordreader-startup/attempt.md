# Program attempt: chordreader startup

Status: `PARTIAL`

## Purpose

The user reports that Tablature still takes too long to open. The existing
reader request renders the selected chart, then submits the complete rendered
chart through a second managed request to rediscover its chord spans. This
attempt retains checked Idriç ownership while producing the displayed text and
its spans together.

## Intended behavior

`j` accepts the same encoded reader state as `b`. A successful reply is `1`,
one scalar-counted `field` containing the rendered chart, and the exact position
rows produced by `c` on that chart. The existing `b` and `c` requests remain
available as independent comparison paths. Invalid stored state remains a
checked refusal. No Android lifecycle, classloader, persistence or musical
ownership is replaced by this change.

## Type-system sketch

### Values and domains

The input is decoded `ReaderState`, including its selected immutable chart,
signed chromatic displacement, capo, optional written interval and optional
display key. `SourcePosition` distinguishes Unicode scalar counts, UTF-8 bytes
and UTF-16 code units. `PositionedChord` has an exclusive end and retains its
exact token text alongside its checked musical meaning.

### Types and signatures

- `RenderedChart` contains displayed `text : Text` and ordered
  `chords : List PositionedChord`, with every span relative to that text.
- `render_chromatic_view : Integer → Text → Either Text RenderedChart`.
- `render_transposition_view : WrittenInterval → Number → Text → Either Text RenderedChart`,
  where the whole number is the capo fret applied after the written movement.
- `render_key_view : WrittenKey → Text → Either Text RenderedChart`.
- `reader_view : ReaderState → Either Text RenderedChart`.
- `decode_library_characters : List Char → Either Text ReaderState` retains
  the existing library decoder and avoids reconstructing its input text in
  `v`, `b` and `j` requests.

The implementation recognizes the original chart once, copies untouched
prefixes and suffixes, and advances output positions over those exact pieces
and replacement spellings. Replacement text is parsed through the existing
checked chord parser so canonical labels and fingering keys have the same
meaning as a later `c` request. A bounded cache reuses replacement text and
its parsed chord for repeated exact source spellings. Original prefixes and
replacement characters accumulate in a reversed character list. A single final
`pack` joins those characters to the untouched source suffix; recursive calls do
not repeatedly copy whole rendered tails or pack/unpack copied lyric prefixes.

### Actions and effects

The new operations are pure. Managed request framing is also pure. Native C
continues to own Android, storage and JNI; Lua only decodes transport and caches
complete replies. Test processes, clocks and filesystem receipts remain host
effects outside the rendering functions.

### Laws, invariants, and errors

For every admitted state, successful `reader_view` must have text equal to
`reader_text` and position rows equal to `recognise_chart` of that text. The
original library and chart remain unchanged. Prefixes, lyrics, whitespace,
CRLF, Unicode and trailing newlines survive byte-for-byte. Scalar, byte and
code-unit offsets must not be interchanged when replacement widths differ.

Only recognized musical tokens are replaced; transformed spellings contain
no token separators, preserving the existing lyric/chord-line decision.
Written transposition followed by capo must preserve the existing intermediate
spelling and reparsing semantics, rather than treating letter and semitone
motions as interchangeable. A replacement that the maintained parser cannot
read is an explicit error, never a fabricated span or a fallback parser.

### Runtime and backend boundary

Required primitives are the already used Text/Char, lists, choices, records,
checked integer arithmetic and pure recursion. The intended production backend
is the existing managed DEX export. Host typechecking/execution, generated DEX,
ART, installed Android startup and physical-device timing are distinct gates.

## Idriç attempt

Source: existing `Chart.idric`, `Reader.idric` and `ManagedCore.idric`, with
independently specified checks in `StartupTests.idric` and `StartupBench.idric`.

Source base: `991ef43743d94d237b91c962d3873cb48b831ca4`.

Compiler: Idriç `0.8.0-e7e03fdc8`, source pin
`e7e03fdc896d3740c735c603b5fed792e6172d83`, the maintained workflow pin.
The verified local executable is
`/workspace/scratch/0c1deec046df/Idric-pinned/_/build/exec/idris2_app/idris2.so`.
Its support library is in that same directory, the verified Chez executable is
`/workspace/scratch/cacefc042759/toolchain/Idric/_/.tools/bin/scheme`, and the
contrib import directory is
`/workspace/scratch/cacefc042759/toolchain/Idric/_/libs/contrib/build/ttc`.

Executed from the current Tablature checkout with those explicit runtime and
import paths: the compiler arguments were `-Werror --check --source-dir
examples/autogenerated/chordreader --build-dir build/startup-managed
examples/autogenerated/chordreader/ManagedCore.idric`.

## Result or failure

The combined renderer and request implementation typechecked without diagnostics
on the pinned compiler. All seven imported modules rebuilt in a fresh, isolated
build directory. `git diff --check` passed.

Inspection of the first generated Chez implementation found that the generic
`concat : List Text → Text` call became `foldl` of string append, despite the
available Prelude fast-concatenation rewrite. That would still copy a growing
rendered prefix. The attempt was revised to accumulate characters with
`reverseOnto` and use the already supported `pack` boundary once. This removes
that dependency on an unobserved compiler optimization. Position-row assembly
retains the existing protocol implementation for direct comparison.

Inspection of the first emitted and independently disassembled DEX then found
a different target risk. Although chart assembly used one `StringBuilder`,
the recursive `replace_view` call was hidden inside an `Either` bind closure.
It became ordinary method recursion while the retained rendering functions
used the backend's checked recursive groups. Host success therefore did not
establish a bounded Android call stack.

The implementation was revised to case-analyze a separate `cached_token`
result and recurse directly from the successful branch. This final source
typechecked and passed all 305 independent host startup checks: 16 literal
goldens, nine exact refusals and 280 comparisons with retained `b` plus `c`.
The complete `Main` suite passed 6,907 checks. Final `Chart.idric` SHA-256 is
`9d7767f4cfcb19604ace00d4aa014b480d0eac9a7fefa4c6705d74f9e1344f03`.
Its generated Chez code assembles the chart with
`fastPack(reverseOnto suffix reversed_characters)`, without generic string
concatenation or copied-prefix pack/unpack operations.

The final independent host benchmark compared complete matching replies over
26 requests per sample. Its median of nine alternating trials was 17.175 ms
for separate requests versus 12.699 ms for the combined request on 45-line
charts, and 256.528 ms versus 188.580 ms on 450-line charts. Both median
durations were about 26% shorter. This isolates the combined request with the
same updated decoder on both paths; it does not measure all changes against
the original application. Exact source/executable digests, test domain and raw
trials, including slower combined-path outliers, are in
[independent-tests.md](independent-tests.md).

The final production DEX was emitted with the same frontend and managed
backend pin `6e1c9619a96f28494ad891a32a06edfb72f3e25b`. Independent baksmali
decoding succeeded. Its size is 874,772 bytes and SHA-256 is
`f60981a32561336c9bff1fce00bd8780021759d6bb3139eb6c68c3f64c576b9c`.
The emitted plan identifies `Chart.replace_view` as a tail-group entry.
Inspection of the decoded artifact confirmed that its entry calls the shared
recursive group once, the group advances among its three states by backward
branches, and it does not invoke itself or its entry methods once per chord.
The chart's final pack creates one `StringBuilder` before its
`appendCodePoint` loop. A second production emission is byte-identical to the
first DEX. This is evidence about generated control flow and reproducibility,
not ART execution.

`Makefile.idric` now requires the exact plan line
`source: Chart.replace_view tail-group entry` and the matching checked managed
recursive-group marker before accepting DEX generation. Both assertions pass
on the final plan; the entry assertion rejects the earlier monadic-recursion
plan with exit status 1. They accompany the maintained independent DEX decode;
they are not a substitute for runtime or application acceptance.

These host and generated-artifact results establish neither Android startup
duration nor physical-device speed. ART execution, APK packaging, installed
Android behavior and physical C67 startup timing are `NOT_RUN` for this change.

## Fallback

None. Existing `b` and `c` remain comparison/reference interfaces and are not
an automatic fallback for a failed `j` request.

## Idriç language work exposed

First blocking capability: none found during checked source compilation. The
generic Text concatenation rewrite did not fire in the inspected host output;
the application uses supported list operations and `pack` instead. The first
DEX output also failed to recognize chart recursion through an Either-bind
closure; explicit branching exposes the same semantic recursion to the current
backend.

Smallest plausible language change: investigate the existing fast-concatenation
rewrite on `concat` specialized to `List Text`, including managed DEX lowering.
Also reduce recursive calls nested in the maintained Either bind and test the
backend's recursive-group discovery. Those compiler investigations are separate
from this application repair.

Acceptance test for that change: a checked `concat` over multiple Text fragments
must retain exact bytes and generate a single text-building operation, with
observable allocation/scaling evidence. Source syntax alone cannot establish
that optimization. Recursive-group acceptance must exercise a long real
managed call without stack growth, not merely a host tail-call implementation.
The displayed-text and span-equality obligations above continue to apply to
this application.

## Evidence boundary

Final checked source compilation, all 305 independent host startup checks,
all 6,907 complete-suite checks, production DEX emission, independent DEX
decoding and the recursive-group inspection passed. Host timings have the
comparison boundary stated above. The earlier concatenation and recursion
findings remain historical evidence of defects caught during this attempt.
ART execution, APK packaging, installed Android behavior and physical C67
startup timing remain `NOT_RUN`; no physical improvement is claimed.

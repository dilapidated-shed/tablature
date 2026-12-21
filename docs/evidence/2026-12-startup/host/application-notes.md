# Chord Changes: startup and semitone latency acceptance

## December 14 investigation

The baseline is the saved reader at `21470de3a7b57dd78a69f62c12a35cbb2770d7f3`.
Its ARM64 development APK (1002, SHA-256
`4990c022e171ffe5971c6510f0d2a78640125b6d1506f6a9e3d3d1550de628c4`)
contains the same managed payload as the [December 11 emulator build](https://github.com/dilapidated-shed/tablature/actions/runs/48852186784/artifacts/16560717209).
The Lua startup path changed between these builds. No installed phone
version or phone timing is inferred from this comparison.

### What still runs on the window thread

1. `ANativeActivity_onCreate` in `android-native/platform.c` sets up normal
   platform Views, callbacks, the listener and the timer. `reader_start`
   in `lua-runtime.c` creates the Lua state and installs the asset loader.
2. Before requiring `app`, `platform_load_idric` reads the full asset,
   compares an existing read-only private copy byte for byte, or stages
   a 0400 replacement with sync and rename. It loads `Idric.Generated`
   and resolves four static methods. A file cache hit still pays class
   loading and any ART verification. The initial library can even be empty.
3. `contingency/app.lua` reads `library.txt` in full, decodes length-prefixed
   UTF-8 fields, copies the songs and originals, resolves the session and
   hands off a model. The native adapter builds Views. A reader preview
   labels the original text and allows Songs and scrolling. A saved empty
   list has no active commands until validation finishes.
4. The coroutine submits work immediately. In a saved reader the checked
   worker recognizes the selected source (`c`) and renders distinct original
   spellings with the saved key, shift and capo (`j`). Lua maps spans and
   updates the preview on delivery. A saved list skips both. Validation
   (`v`) checks one snapshot through 32 KiB, otherwise groups of whole
   songs and a cross-song index. Encoding, polling, a final byte-for-byte
   file check and enabling editing still use the window thread. A 20 ms
   timer delivers results. Multiple updates can precede the same frame.

### Cost of one pattern match

In the December 11 full process logs the setlist screen used no chart
request. Yet ART verified `__idricManaged486` on the main thread. The
generated plan names it `Key.degree_semitones`. The two rows below are
individual upgraded-library, cache-hit x86_64 launches. All entries are
milliseconds. Verification is included in class time, which is included
in startup. Resume follows startup.

| API | Stage | Class | Of which verification | View call | Reader startup | Resume |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 29 | 3 | 268 | 197.171 | 13 | 286 | 124 |
| 34 | 2 | 187 | 150.372 | 22 | 216 | 272 |

The mode-first table already had 1,751 constant alternatives in the
compiler's intermediate form. On the pinned compiler the private helper
now takes degree first. Both modes still agree at degrees 1, 2, 4 and 5.
All 2,142 KeyRows results match the archived bytes. The managed DEX fell
from 933,872 to 609,368 bytes. The method used 163,312 then 1,059 code
units. Only its body and two argument moves at its caller changed.
The CI target `degree-plan-test` checks branch and register counts by source
name. A change in generated names alone does not break that check.

### First run and evidence

When no file exists, the initial resume used to validate and synchronously
write defaults. It now uses the existing checked worker and private staging
worker. New, Import and an incoming share can supersede that session before
publication. The app requires exact checked bytes and file absence before
publishing the first snapshot. It can retry after a refusal. A process
closed before the first write may start again with no defaults file.
Existing songbooks still use the saved-state path, including refusal of
unreadable or changed data. The checked core, file format and cache rules
remain the same.

`make -f Makefile.idric comparisons` exercises missing, saved empty and
populated states, including early actions and stale replies.
`startup-benchmark` emits the host Lua model and callback intervals as
well as in-process Chez request times. See the [Android frame and input
probe](android-observer.md) for the
separate device observations. A smaller DEX does not determine a startup
duration. The edited build has no Android or physical C67 timing here.

## December 13 C67 reader update

The multi-import build at `cc6bec031be87bf376e660c2b5f8fb32904431e1`
ran a complete saved-library check on the window thread at sizes up to
32 KiB. Above that boundary the reader waited for every song group and
the cross-song check before showing a chart. Both paths also read custom
fingerings and resolved named keys at startup.

On a saved reader launch the app now presents the original text, marked
as such, with a working Songs button. The existing worker first recognises
the selected source and renders the saved pitch and spelling. The same
worker then checks the songbook. The 32 KiB boundary only determines how
the checks are grouped. Paging, reading and manual scrolling are available
during these checks. Transpose, editing, saving and other controls appear
after validation. A final byte comparison guards against a changed or
missing file. A different song chosen during startup gets a read-only
preview, followed by a checked open when the library is ready. The app
loads custom fingerings on the first diagram for each instrument.

The checked core still runs on all the data. DEX loading, the initial
private file read, Lua framing and View construction remain synchronous.
That revision retained the original synchronous initial save on first run.
The time to full controls can include both chart work and library checks.

The host test in `contingency/opening-test.lua` holds worker replies and
interleaves navigation, file changes, pause, import and failed checks.
The 1,462-byte and 79,222-byte fixtures both showed the checked chart
after two worker replies. The latter previously required six. These are
operation counts from the Lua adapter and checked Idriç host program.
The worker and Views were simulated. Android startup timing is unmeasured.

For a restored song, the installed test now requires a source preview,
one checked update with spans, and a final control update that reuses
the chart. It checks the worker thread IDs, successful handoff to the
main thread, unchanged bytes and restored scroll. The historical startup
contracts below describe earlier revisions.

The earlier performance candidate removed redundant startup DEX writes and
repeated library field scanning, and records Android main-thread timing. The
December 5 startup proposal also combines checked chart rendering and span
production and avoids a second unchanged startup View. Its host improvement
does not establish the physical MIRO C67 startup duration.

## December 5 startup proposal

The patch starts from performance head
`991ef43743d94d237b91c962d3873cb48b831ca4` in
[dilapidated-shed/tablature PR #13, “Avoid redundant checked chart rendering and library validation during reader interactions”](https://github.com/dilapidated-shed/tablature/pull/13).
It is an isolated review patch, not a published APK.

The retained November 29 API34 restored-reader log from
[run 46308745844](https://github.com/dilapidated-shed/tablature/actions/runs/46308745844)
records 680 ms for rendering and 458 ms for subsequent recognition of a
1,423-byte displayed chart. DEX staging/class loading took 2/127 ms. The first
View took 31 ms; initial resume then spent 128 ms validating the library and
26 ms building the same View again. The startup and resume timers sum to
1,456 ms. This is one x86_64 emulator trial, not a first-frame or C67 result.

The new checked `j` request returns the displayed text and its chord spans
together. It recognizes the original chart once, retains the exact printed
chord semantics, measures Unicode scalar/UTF-8/UTF-16 output positions, and
assembles the text with a linear character accumulator. Up to 16 exact token
spellings are reused within that render. The existing `b` and `c` operations
remain independent comparison paths; a failed `j` is not replaced by either.
The `v`, `b` and `j` commands also pass their existing character list straight
to the checked decoder instead of packing and unpacking the entire payload.

The Lua adapter validates the complete framed result before caching it. An
unchanged resume still validates/adopts saved state and retries failed writes,
but preserves a completed View tree. Failed rendering or presentation,
changed external state, and the autoscroll pause label still trigger the
required retry or redraw. Original chart bytes, durable writes and musical
ownership remain unchanged.

The exact pinned host build passed 6,907 core assertions, including 305 new
startup cases. Production Lua plus actual checked request replies passed
restoration, transposition, capo, key choices, recreation, source preservation
and corrupt-state refusal. Separate transport controls reject 14 intentional
mutations and 18 malformed/missing replies. See the
[independent tests and raw benchmarks](independent-tests.md)
and [real-reply frontend integration](frontend-integration.md).

Nine alternating host trials at each chart size measured median totals of
17.175 to 12.699 ms for 26 requests over 45-line synthetic charts, and 256.528
to 188.580 ms over 450-line charts. These are about 26.1% and 26.5% shorter for the
combined operation. Both paths use the same decoder; these numbers isolate
chart fusion, not the whole patch, Lua coordinate validation, Android runtime
or visible startup.

The existing Android workflow now runs the host tests and retains a benchmark.
Its installed acceptance requires one `j` per semitone action with no separate
`b`/`c`, and exactly one restored startup View with checked library admission.
The observer's positive and refusal self-tests pass on the host. Running those
assertions against an installed API29/API34 candidate, signed packaging and
physical C67 startup measurement remain pending. No physical fix is claimed.

## Phase boundaries

- `DEX_LOAD cache=hit|miss stage_ms=... class_ms=...`: APK DEX extraction,
  exact read-only private-cache verification/replacement, and managed class load.
  The immutable APK asset remains the authority. Read-only mode 0400 is required
  before loading dynamically generated code on Android 14.
- `APPLICATION_STARTUP total_ms=... after_dex_ms=...`: native and Lua startup,
  including loading saved state, initial checked chart work and view construction.
  This **does not measure first visible frame**.
- `IDRIC_REQUEST code=u|v|b|c ... elapsed_ms=...`: checked reader transition,
  durable-state validation, chart render, and chord recognition respectively.
- `IDRIC_REQUEST code=j ... elapsed_ms=...`: combined checked rendering and
  chord spans used by the December 5 proposed frontend. Historical `b`/`c`
  recordings remain separate operations and must not be relabeled.
- `PRIVATE_WRITE file=library.txt ... elapsed_ms=...`: native atomic and durable
  library write (including fsync and rename). Original chart bytes are preserved.
- `VIEW_PRESENT elapsed_ms=...`: synchronous JNI view construction and
  `setContentView`, not Android's later layout/draw.
- `EVENT_LATENCY event=up|down ... elapsed_ms=...`: synchronous Lua event
  including the checked work, native save and presentation. It excludes input
  dispatch before the Lua callback and eventual display compositor latency.

Ordinary 20-ms autoscroll (`e`) requests are deliberately not logged unless
they take at least 16 ms, to limit measurement interference.

## Collect on MIRO C67

Use an authorized host ADB or an ADB-shell-equivalent session with logcat
access. Do not clear the app's stored data or uninstall the installed chart
library. Install only a qualified ARM64 development candidate with its
expected signer and package identity.

```sh
adb logcat -c
adb shell am force-stop org.isomorphisms.chordreader.dev
adb shell am start -n org.isomorphisms.chordreader.dev/org.isomorphisms.NativeViewActivity
# Once reader is visible, force-stop and reopen to exercise DEX cache reuse:
adb shell am force-stop org.isomorphisms.chordreader.dev
adb shell am start -n org.isomorphisms.chordreader.dev/org.isomorphisms.NativeViewActivity
# In the reader, press + semitone several times, then - semitone.
adb logcat -d -v threadtime -s ChordReader:I > chordreader-c67-timings.log
```

For the second launch, require `DEX_LOAD cache=hit` with a successful class
load. Distinguish `stage_ms` from `class_ms` and `after_dex_ms`. On
transposition, compare `EVENT_LATENCY` with the nested `u/v/b/c` managed
requests, `PRIVATE_WRITE`, and `VIEW_PRESENT`. Collect more than one trial;
report the exact installed APK/hash and whether the reader restored a long song.
The hosted Android API29 and API34 checks retain interaction latency logs,
but emulator timings do not substitute for physical C67 results.

## Installed semitone trial

The [November 17 emulator run](https://github.com/dilapidated-shed/tablature/actions/runs/43990509642)
at `7bee42f7` retained the API34 log. On its 26 semitone taps, synchronous
callbacks had a median of 541 ms, a nearest-rank p95 of 841 ms and a maximum
of 1,108 ms. Checked chart rendering and recognition together accounted for
11,396 of 15,020 ms. These values describe the hosted fixture.

Chart recognition now stops testing unbracketed words as soon as a line fails
to parse as chords. On a lyric line, explicit bracketed chords still count.
Chord spans are produced in reading order, eliminating the chart-wide sort and
duplicate search from both rendering and highlighting.

Each emulator trial keeps its own `android-semitone-window.log` and
`semitone-latency.tsv` under `acceptance-run/<run-id>-api<level>/`. The TSV
reports count, nearest-rank p50, p95 and maximum in milliseconds for each
direction and for all 26 callbacks. The raw window can be summarized again
with the host Lua runtime and `ci/semitone-latency.lua`.

## Source-level performance changes

The private DEX file is reused only on a full byte-for-byte match to the
packaged asset, regular-file identity and exact read-only mode. Mismatched,
missing, writable, or symlink paths take the existing atomic replacement route.
The checked `read_field` parser now consumes exactly the declared Unicode
scalar count and stops, rather than scanning the entire trailing library for
each short field. The existing checked Idriç ownership of musical operations
and corruption refusals is unchanged.

Remaining possible costs include full-library serialization and validation,
full chart recognition, JNI View rebuilding, synchronous persistence, and
Android layout. Use the phase records to prioritize them; do not attribute
the stall to a particular subsystem without measurements.

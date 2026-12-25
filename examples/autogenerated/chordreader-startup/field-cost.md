# Reading an existing chart

The effectful boundary reads one immutable UTF-8 snapshot. The pure reader
receives text and produces either a complete reader state or a refusal.
Count Unicode scalars, preserve empty fields, line endings and the suffix
after each field, and reject any short field. A declared count is never an
allocation size. Output wire bytes must be the same on Chez and managed DEX.

* `field : Text → Text` should use the scalar length primitive.
* `split_field_chars : Number → List Char → List Char → Maybe (Text, List Char)`
  consumes one scalar per iteration. The third argument holds the reversed
  prefix. A successful result packs it once and returns the unconsumed suffix.
* `recognise_characters : List Char → List PositionedChord` should accept
  the existing request tail directly. A failed whole-line parse still allows
  bracketed chords. Offsets count scalars, UTF-8 bytes and UTF-16 units.
* Reading a list of songs must preserve order and reject duplicate identifiers
  and unknown original or selected song references. A sorted map can track
  membership and backup presence independently of the list under construction.

The runtime target is the checked managed export of `application_request`.
In the old lowering a non-tail field split saves a managed continuation,
then calls a function through the generic dispatcher per character.
Check the emitted plan as well as the results. Host timings alone cannot
tell us whether the Android code changed.

The external ART observer takes command and expected-reply file paths,
reads their UTF-8 text outside each timed interval and calls the exported
function directly. It records elapsed nanoseconds and the change in ART's
process-wide cumulative bytes allocated. The latter includes counter
overhead and other threads. It is neither retained nor peak memory. These
runtime counters and the DEX invocation are outside the portable Idriç API.
The observer belongs only on the host test class path.

## Test record

The base was Tablature fa5389c097b4d05bfcc75b2d41b9115726878974. Its
rebuilt managed code matched the saved C67 Import APK byte for byte
(DEX SHA-256 dfe0436d28f7a686d366320b3c8201a01f7f8b998718b9846e94e7a8864755a2).
Both variants used Idriç e7e03fdc896d3740c735c603b5fed792e6172d83. Only
the managed DEX backend moved from android-NDK
6e1c9619a96f28494ad891a32a06edfb72f3e25b to
a2c30add7bb9fda06e00958b5fca960849e903ac. The latter reuses common
BigInteger constants. The packaging and native callback pins did not move.
Two emissions of the new managed payload matched at SHA-256
4fa89f6513170d4ec3d32e48f2d99db176986f5ac87066c200669d9d5b8167f9.

A one-song synthetic file contains 1,511 chart bytes, 1,597 serialized
bytes, 200 displayed spans and some repeated lines. The existing line
deduplication yields the same 1,080-byte recognition input on both paths.
Every variant returned the same 1,347-byte response including positions.

| Reader | DEX emitter | DEX bytes | Median allocated bytes for recognition |
| --- | --- | ---: | ---: |
| Base | 6e1c9619 | 609,368 | 15,523,840 |
| Base | a2c30add | 591,240 | 8,126,464 |
| Revised | 6e1c9619 | 522,732 | 5,865,472 |
| Revised | a2c30add | 503,772 | 2,342,912 |

These are Linux x86-64 ART 10 results. In the balanced series, run four
processes per variant, rotating run order. Within each, replay six calls
per phase in this order — full restore, open, recognize, render, compact
restore. Exclude the first repetition of each phase for those medians.
All four variants receive identical inputs, isolating the backend and the
Idriç changes. The table cannot attribute the entire compiler effect to a
single instruction change. Android 10 x86-64 repeated recognition twice
with each endpoint DEX and gave 15,548,416 and 15,630,336 bytes before,
2,342,912 and 2,359,296 after. Emulator timings are omitted.

The fresh series ran eight alternating pairs of Linux ART processes. Each
made the real four requests in order, once each, using its own app's restore
payload. Median total time inside the four exports was 445 ms before
(range 330–666 ms) and 94 ms after (74–271 ms). Median allocated bytes
were 19,865,600 and 3,014,656. The host was shared. This excludes process
launch, Java/native transfer, file I/O, worker scheduling, UI and drawing.
The C67 has no measured tap-to-screen result here.

The whole series replayed all restore requests for 560 songs in a single
process per version. The revised request and reply exactly match the old
last pair. Earlier checks echoed chart text that the app already validated
as opaque UTF-8. Omitted text now stays in the original immutable snapshot.

| Restore for 899,262 stored bytes | Base | Revised |
| --- | ---: | ---: |
| Managed calls | 57 | 1 |
| Request bytes | 908,768 | 5,729 |
| Cumulative ART allocated bytes | 1,902,002,464 | 23,937,024 |
| Extra Lua peak bytes during restore | 4,199,666 | 1,307,040 |
| Extra Lua peak bytes during subsequent open | 1,046,038 | 1,922,543 |

The first navigation can still allocate a new full snapshot and a shared
record block, explaining the larger incremental Lua peak at that step.
Restoring still reads the whole file and compares it again before admission.
The second read compares chunks against the original bytes. Saving a new
position still writes a complete snapshot. The looper wake-up removes
waiting for the next 20 ms poll when the worker signals successfully.
Its physical-device timing is unmeasured.

## Replay

Use the Lua host and meter described in perf/README.md. Pass an existing
empty directory as argument 7 to perf/import.lua after ROOT, CHECKED_REQUEST,
LABEL, 1, SONGS and 1024. Run with SONGS equal to 1 or 560, using the same
harness for both project roots. This mode captures the restore and first
open, then stops. A normal run without that directory also checks saving,
importing and reopening. Keep the same ABI and ART options for comparisons.

Assemble perf/ReaderCost.smali with smali 3.0.10 as a separate observer
DEX. Run test.ReaderCost on the class path with the managed DEX, using
ART 10 with --64 --no-compile. Pass each .in path immediately followed by
its matching .out path, then the positive repeat count. Each row contains
the request path, zero-based repetition, elapsed nanoseconds and cumulative
allocation delta in bytes. One input path alone prints the checked reply.
The 618 observations in Tablature-reader-trials.tsv include both byte
digests and the DEX digest. The Android observer uses test-only runtime
access. No counter code ships in the reader.

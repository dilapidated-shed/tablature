# Independent reader startup checks

## Type sketch before implementation

The semantic inputs are an immutable chart `Text`, a `ReaderState`, signed
chromatic displacement, nonnegative capo position, and optional declared
written keys or display spelling preference. The output under test is the
checked `application_request : Text → Text` response for `j`: status, a
scalar-counted rendered text field, then ordered chord span rows containing
Unicode scalar, UTF-8 byte and UTF-16 code-unit offsets, canonical chord names
and fingering keys. Ends are exclusive.

`startup_tests : List (Text, Bool)` first compares that response against literal
expected text, lengths, positions and musical labels. These expectations are
specified independently of the new renderer. Existing `b` followed by `c`
provides an additional differential comparison, not the golden oracle.
Invalid persistence must produce the same explicit refusal as the checked
reader decoder, including unknown songs and inconsistent declared keys.

The benchmark is a checked host command. It generates the same input sequence
for `b` plus `c` and for `j`, consumes each complete response, compares matching
checksums, and reports monotonic durations in nanoseconds. The host clock and
terminal output are its only effects. It is not an Android or first-frame
measurement. No numerical pass threshold is inferred from one host run.

Required facilities are existing Idriç Text, records, lists, signed integers,
checked library decoding, `System.Clock`, command arguments and IO. No new
language or runtime feature is proposed. Compilation and execution results
will be recorded after running the workflow-pinned compiler.

The first golden execution found two incorrect test expectations: they assumed
flat names for an upward semitone from natural roots. The retained musical
contract prefers sharps for that case (`chromatic_prefer_flats`, unchanged by
this work). The literals were corrected to C♯, G♯ and A♯m. Pitch, positions,
field lengths and differential comparisons were not relaxed.

## Executed host result

The workflow-pinned compiler source
`e7e03fdc896d3740c735c603b5fed792e6172d83` passed strict checking and Chez
compilation. `StartupTests` then printed `PASS 305 startup checks`: 16 literal
goldens, nine exact refusal cases and 280 comparisons with retained `b` plus
`c`. Main imports this same suite. The comparison domain includes cache
eviction beyond 16 unique spellings, bracket and parenthesis forms, combining
marks, astral accidentals, multiple line endings, positive and negative
semitones, capo, display key, and written-key changes followed by capo.

The host was Linux x86_64, Debian 13. The benchmark checks exact complete
responses before timing, warms both paths, consumes every response character,
and alternates which path runs first. Each sample executes 26 requests: shifts
−6 through +6 over one synthetic sparse chart and one dense chart. Input
serialization is outside the timed interval. Both paths use the same new
decoder and compiler; the comparison isolates the combined rendering request,
not the entire patch against its ancestor. The old path's responses are framed
to the same complete output as `j` before consumption.

| Lines per synthetic chart | Separate `b` + `c`, median of nine | Combined `j`, median of nine |
| --- | ---: | ---: |
| 45 | 17,174,760 ns | 12,699,157 ns |
| 450 | 256,528,192 ns | 188,579,911 ns |

The corresponding median elapsed times were about 26% shorter at both sizes.
Raw alternating trials are retained in `benchmark-45.tsv` and
`benchmark-450.tsv`, including slower combined-path outliers. They are host
measurements. Lua transport and coordinate checks, DEX/ART, JNI, native View
construction, startup lifecycle, first-frame visibility and physical C67
latency were not exercised by this benchmark. These final results include the
explicit-case renderer recursion repair needed by the DEX backend.

### Exact tested identities

| Material | SHA-256 |
| --- | --- |
| `StartupTests.idric` | `4d32e7f028c14d51254ed939f0924e76e536a39b9a6da3ed07eeef8321ddfb24` |
| `StartupBench.idric` | `2e8c18f35420642587f7d0813421e9feee185cfeaa42588e9f9c141affa58aad` |
| `Chart.idric` | `9d7767f4cfcb19604ace00d4aa014b480d0eac9a7fefa4c6705d74f9e1344f03` |
| `Reader.idric` | `853d41ed7769d3e8ace6677d93ab092f79cf4eb753361feb1fb148b01eb4d564` |
| `ManagedCore.idric` | `05c9dbe3a91076ee1248f8f2c023bd99b590fd292be41e92fb5bfb70989b8330` |
| Compiled startup tests, Chez program | `6ac6304b48a5c9d2a1fccce2d2bd9360306194353d6bc9bc022b66e4d19c4dfa` |
| Compiled benchmark, Chez program | `6c5141045877654b883485e3f97d199934eeac9b17e0cbfd49ce8fba0b26acc8` |

## Language boundary

There was no blocking language capability. The initial benchmark used `mod`
directly on `Number`; the checked compiler correctly refused the missing
`Integral Nat` instance. Converting the nonnegative trial ordinal to `Integer`
at that arithmetic boundary fixed the program. All tests and measurements ran
through checked Idriç, without a language fallback.

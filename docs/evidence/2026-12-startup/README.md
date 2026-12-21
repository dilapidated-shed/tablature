> Archived December 14 review. The linked history contains the source of the original bundle. This copy includes the checks, tables and small compiler receipts. Large generated DEX plans, full ANF dumps and binaries are omitted.

# Tablature cold start • December 14, 2026

**The strongest measured lead is verification of a single scale table.** Even when the app opened a setlist with no chart to render, Android spent 197.171 ms on API 29 and 150.372 ms on API 34 verifying that method. Those are two earlier emulator trials. Both alternative patches eliminate almost all of its generated control flow. Their effect on Android launch time remains unmeasured.

## Which build was investigated

I recovered the saved candidate `21470de3a7b57dd78a69f62c12a35cbb2770d7f3` and checked it against the development package `Tablature-C67-Startup.apk` (arm64-v8a, version 1002, SHA-256 `4990c022e171ffe5971c6510f0d2a78640125b6d1506f6a9e3d3d1550de628c4`). Its five Lua application assets match the saved source. The package's 908-byte `classes.dex` listener is separate from the 933,872-byte managed music asset. This establishes the candidate under review. The installed C67 version is unknown.

[Tablature #15](https://github.com/dilapidated-shed/tablature/issues/15) inspected `b56719fc`. [dilapidated-shed/tablature PR #18, “Combine Tablature web-search feedback, screen-on behavior and faster semitone changes”](https://github.com/dilapidated-shed/tablature/pull/18) supplied the [December 11 build](https://github.com/dilapidated-shed/tablature/actions/runs/48852186784/artifacts/16560717209) at `0c74f95880d8d1c82453af4848cc81212b33fb86`. Its x86_64 APK SHA-256 is `9de9144dee757e3725f3b3dbd2a431cfcf6cf31be843ce125c09fdbe949d856c`. That APK and the later ARM64 candidate have byte-identical managed DEX. Changes in Lua preclude transferring complete launch times between them.

## What the emulator measured

I recovered 44 distinct launches from nine hosted runs. All had saved data and private DEX cache hits. Thirty used the exact managed DEX in the saved candidate. Of those, ten have full process logs and twenty filter by application tag. Seven of the ten explicitly report the same main-thread ART verification taking 150.372–354.882 ms, or 69–88% of the corresponding class interval. Missing warnings give no duration. The logs do not sample a first install or a cache miss.

These are six individual x86_64 sessions from December 11. Values are milliseconds. Reader startup starts at `reader_start` and contains DEX, synchronous checks and View construction. Resume follows it. A verification time is part of the class interval. Never sum these nested columns. Displayed byte counts are for the chart alone.

| API and screen | Stage | Load class | Verify degree | Recognize c | Render j | View call | Reader startup | Validate v | Resume |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 29 setlist | 3 | 268 | 197.171 | — | — | 13 | 286 | 124 | 124 |
| 34 setlist | 2 | 187 | 150.372 | — | — | 22 | 216 | 272 | 272 |
| 29 reader, 30 B | 3 | 308 | unknown | 20 | 26 | 21 | 382 | 21 | 22 |
| 34 reader, 30 B | 2 | 278 | unknown | 65 | 57 | 69 | 482 | 104 | 104 |
| 29 reader, 1,423 B | 3 | 278 | unknown | 192 | 28 | 23 | 526 | 21 | 21 |
| 34 reader, 1,423 B | 2 | 121 | unknown | 547 | 71 | 30 | 773 | 140 | 140 |

The API 34 setlist warning also reports about 15 MB of peak verifier allocation for the method. The large reader's 547 ms recognition cost shows why work ordering matters even after the verifier improves. Earlier November 29 API 34 measurements recorded 680 ms of rendering and 458 ms of recognition for the 1,423-byte chart on a different path. This history cannot establish a speedup between releases.

**Frame and input.** The first application frame is unknown in these logs. `VIEW_PRESENT` ends at the synchronous View call. Layout, drawing and composition may follow. The 30-byte reader logs show successful Share callbacks lasting 150 and 324 ms on API 29 and 34. From the first View log to callback completion the intervals were 2,619 and 5,915 ms, including test waits. They do not establish first readiness. The setlist callbacks lasted 30 and 23 ms. The restored long-reader logs have no successful first tap recorded in that window. See [the 44-row ledger](archive/startup-history.tsv) and [source log excerpts](archive/startup-excerpts.log).

## Where work occurs now

1. Android creates the NativeActivity, prepares ordinary Views, registers callbacks, loads the listener and starts a 20 ms timer. The reader creates a Lua state and asset loader.
2. Before requiring the application, `platform_load_idric` reads the complete packaged DEX, compares a private read-only cache or syncs and renames a replacement. DexClassLoader loads `Idric.Generated` and resolves four methods. Even an empty library pays this cost.
3. Lua reads and decodes the entire private songbook. UTF-8 field framing, all song and backup copies, setlists and session selection precede the first View. A selected song shows its original text, explicitly labelled, with scrolling and Songs. A list offers read-only browsing. A saved empty list waits for validation to offer editing.
4. The saved candidate already submits recognition of the selected chart to a worker **after** handing off the preview. Lua builds an index of distinct spellings. The checked worker renders them with the saved musical settings. Lua reconstructs the chart with scalar, UTF-8 and UTF-16 positions. A saved list skips those chart requests.
5. The same worker validates the snapshot. Above 32 KiB, it checks groups of whole songs including originals, followed by the cross-song index. Final comparison against the file precedes editing and transposition. Unchanged restoration writes nothing. Custom fingerings load on demand. Search and a custom font are absent from this path.
6. With no file, the saved candidate still validated and wrote defaults synchronously in resume. This patch moves that check and the temporary file write and sync off the UI thread. It keeps final publication on the event thread. New, Import and an incoming share can supersede unpublished defaults. Refused or mismatched replies, a changed file, and stale completions cannot authorize the initial write. Destruction before completion can leave no defaults file. Subsequent opening starts fresh.

In the [previous operation comparison](archive/dec13-work-order.tsv) the 1,462-byte reader went from four synchronous commands through resume to zero. The 79,222-byte reader reached checked chart output in two worker replies instead of six. These earlier gains were already in the investigated candidate. In the patched host integration tests both readers still show the checked chart after two replies, followed by one and four validation requests respectively. The saved empty file gets one validation and zero rewrites.

## Compiler and runtime diagnosis

The [pinned Idriç compiler](https://github.com/isomorphisms/Idric/tree/e7e03fdc896d3740c735c603b5fed792e6172d83) starts with the first pattern column under the default runtime policy. The original helper mixed mode wildcards with major and minor tags. After a degree mismatch the compiler kept copying the remaining clauses. The resulting repetitions are visible in the case tree and in administrative normal form **before** the [pinned Android backend](https://github.com/isomorphisms/android-NDK/tree/6e1c9619a96f28494ad891a32a06edfb72f3e25b) emits DEX. ART verified all that code on a screen that never needed a scale calculation.

| Controlled build | Constant alternatives | DEX bytes | Method registers | 16-bit code units | Disassembled instructions |
| --- | ---: | ---: | ---: | ---: | ---: |
| Original source, pinned default | 1,751 | 933,872 | 3,155 | 163,312 | 71,832 |
| Original source, existing `-Xcase-tree-opt` | 88 | unmeasured | — | — | — |
| Degree first in Tablature, pinned default | 14 | 609,368 | 49 | 1,059 | 505 |
| Original source, patched Idriç default | 14 | 609,368 | 49 | 1,059 | 505 |

The smaller method uses 99.35% fewer code units. The full DEX shrank 324,504 bytes (34.75%). The two outputs have different hashes because the compiler-only change preserves the original argument order. Applying both produced the same KeyRows case dump as the application patch alone. The structural gains overlap.

**Tablature.** Use the degree-first helper on the current pin. Only the private function and its caller change in the disassembly, with 545 other methods identical. Degrees 1, 2, 4 and 5 are shared, and only 3, 6 and 7 need a mode branch. Keep the independent first-run scheduling and regression tests. The remaining synchronous costs are DEX loading, whole-file reads and copies, model construction and View work. For large collections the next candidate is a bounded preview tied to the exact library revision, selected song, original source, written key, shift, capo and viewport. Reject mismatches and preserve the full checked admission before edits. There is no font or renderer change here.

**Idriç.** The separate compiler change picks a closed constructor column first in a narrow two-argument runtime case involving mixed nullary tags and variables. It retains row priority and the existing viability check. Erased inputs, delayed or indexed types, compile-time matching and the opt-in heuristics keep their existing paths. Keep the original table as a regression test. Further qualification should include the full compiler suite, other consumers, case growth in the opposite direction and compile-time memory. No new syntax is needed for this case.

**Managed runtime.** [Android NDK #49](https://github.com/isomorphisms/android-NDK/issues/49) calls for identifying the actual lowering route. This build used `--cg dex --directive managed-exports`. The checked export header confirms the route even though the older runtime label says `checked-platform`. Backend work should report route and per-method sizes, then isolate remaining text scans, boxing, allocation, GC and JNI overhead. The evidence for this particular expansion points upstream of lowering. Cache hits here spent only 2–3 ms in staging across the six December 11 samples. Weakening private-cache verification is unwarranted. If class loading still dominates, compare deferred loading or separate export classes. A worker needs its own JNI environment, lifetime-safe references, cancellation and explicit readiness. Merely placing the loader after `setContentView` on the same callback can still block drawing.

## Host measurements of the patched reader

Linux x86_64, Lua 5.4.7, 15 trials per row, alternating order, synthetic songbooks, warmed temporary files. Medians in milliseconds of process CPU time. Each trial reloads modules inside an existing Lua VM. The first model interval begins before module loading and ends at the callback to present. File time is the initial lookup or read. Other work includes framing, copying, state setup and model assembly after loading. Independent medians need not sum. The last column is a separately verified callback duration with worker replies withheld. It excludes Android input, Views and pixels.

| Initial state | Bytes | Modules | File | Other work | First model | Early action and duration |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Missing | 0 | 3.113 | 0.016 | 0.113 | 3.289 | New 0.021 |
| Saved empty | 68 | 3.873 | 0.011 | 0.140 | 4.002 | No action until validation |
| List, 2 | 1,399 | 3.606 | 0.013 | 0.142 | 3.836 | Open first 0.005 |
| Reader, 2 | 1,401 | 3.077 | 0.013 | 0.137 | 3.214 | Songs 0.007 |
| List, 56 | 79,159 | 3.391 | 0.058 | 0.711 | 4.535 | Open first 0.005 |
| Reader, 56 | 79,161 | 3.078 | 0.057 | 0.732 | 3.878 | Songs 0.024 |
| Reader, 560 | 890,187 | 3.398 | 1.189 | 7.643 | 13.386 | Songs 0.029 |

All three reader sizes queued the same 18-byte recognition command. The entire file still affects preview cost. These host samples ran in a shared environment with concurrent compilation. Their absolute durations vary with load. They exclude VM creation, native I/O differences, DEX and display.

The checked benchmark separately times complete request handling and a checksum inside a running Chez process. It checks response success and exact validation round trips. After excluding round 0, the medians over 15 rounds were 0.030 ms for empty validation (69 scalars), 0.215 ms for one song (1,373), 7.553 ms for a larger validation input (32,238), 1.485 ms for recognition (1,287) and 0.061 ms for compact rendering (88). These are independent synthetic commands. Their timings cannot be added to the Lua or emulator figures. [Presentation trials](host/startup-presentation.tsv) and [checked requests](host/startup-checked.tsv) retain every sample.

## How to verify Android performance

The [observer](host/android-observer.md) timestamps launch, first View-call completion, first reported Activity surface presentation, the first scripted tap and its successful Key & capo callback. It requires the same process and newly visible capo controls. Unsupported, stale, ambiguous, wrapped or unresolved frame histories produce `UNKNOWN`. Layer history indicates compositor presentation, with no proof of exact displayed text or physical light emission. The tap follows restoration and accessibility checks, so its success supplies an upper bound for that action. A separate early Songs trial is needed to find the earliest usable preview.

For a controlled comparison, apply the observation changes to both builds. On disposable profiles alternate baseline and patch over at least ten force-stopped launches per variant and state. Test a missing file, a valid empty file, a populated list, the same short and long restored charts and a large library with a fixed selected chart. Keep install or upgrade cache misses separate from process restarts with hits. Record the APK digest, build fingerprint, file digest, PID and failure count per trial. Compare medians and tail values for presentation and interaction independently. Check the rendered transposition, capo, source bytes, setlists, scroll, save and relaunch at the end. Preserve the original library on any real phone.

There was no connected Android target, runnable emulator or local Android SDK in this session. The observer passed 27 host self-tests, including timestamp rejection cases. The updated candidate has no ART, compositor or Android input sample. The physical C67 remains unmeasured.

## Patches and verification

| Starting point | What to use |
| --- | --- |
| Saved reader `21470de3a7b57dd78a69f62c12a35cbb2770d7f3` | [Tablature.patch](Tablature.patch) for the complete change including measurement |
| [December 11 source](https://github.com/dilapidated-shed/tablature/tree/0c74f95880d8d1c82453af4848cc81212b33fb86) | [from-December-11.patch](patches/from-December-11.patch) includes the intervening menu, import and preview work |
| [Shared Git base](https://github.com/dilapidated-shed/tablature/tree/eb50c84bb5fb0448dd47dacb0fe075add62527ce) | [published reader history](https://github.com/dilapidated-shed/tablature/commit/a91e0839b32b7d31a66d713df1634412a06b9320) carries the preserved history through local branch `perf/open-reader-dex` |
| Only one part of the app change | [degree order](patches/degree-only.patch), [first-run scheduling](patches/initialization-only.patch) or [measurement](patches/observations.patch) |
| [Idriç at the application's pin](https://github.com/isomorphisms/Idric/tree/e7e03fdc896d3740c735c603b5fed792e6172d83) | [Idric.patch](Idric.patch) for the general compiler rule and golden test. No Tablature dependency update is required for the application-only fix. |

Each complete application route was checked against tree `c364bf18d660246f8ced93b8aad80375cffcff8e`, local commit `a6f7037da4f14a8d8d9d5d9b8b81c40801ef6bd7`. The compiler patch reproduces tree `1e0dd3d8158eb2e3c5c7bf07f6a4d1e38b9f5356`. Use one baseline route per repository. The development APK from December 13 is the input. This package contains source patches and managed DEX evidence, with no new signed APK, release, remote branch or installation.

- [Host log](host/application-tests.log) covers the 6,953 core checks, 2,142 key comparisons, 1,049 music comparisons and integration tests for persistence, early navigation, raw and transposed charts, emoji, original backups, setlist duplicates, stale responses, failed writes, cleanup, import and recreation. The Lua transport ran against compiled Idriç responses for integration, with controlled I/O and delivery. The stage tests also use injected transport faults.
- [Controls](host/controls.log) show the old DEX and synchronous first resume fail the new checks. [Observer tests](host/observer-tests.tsv) exercise the independent frame and input logic.
- [Application DEX comparison](artifacts/application-dex.txt) and [compiler results](compiler/results.txt) describe the builds and the 18 focused compiler fixtures. All three [DEX structures](artifacts/comparison.txt) were checked. The disassembly model sampled 68 inputs per build and rejected a changed minor seventh. It implements a limited subset of these instructions. It supplies no ART runtime measurements.
- The archived DEX and its reproduction matched byte for byte. Three emissions of the application patch matched, including a [clean build](artifacts/clean-build.log) of the pinned driver. The [plans and intermediate forms](artifacts/) allow source-to-method comparisons. `full.anf` contains complete compiler output. The smaller `*.checked.anf` is an export receipt.
- The updated hosted workflow is configured to build the comparison tests and both startup benchmarks, check the method plan, and run Android acceptance on API 29 and 34. In this session the corresponding host programs and managed payload were built locally. The complete hosted workflow and the full Idriç test suite have not run for these changes.

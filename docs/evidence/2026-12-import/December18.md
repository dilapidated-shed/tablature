# Tablature on C67 • 18 December 2026

The reader now shows the stored chart in a scrollable preview as soon as the song is selected. The checked selection, chord positions and styling follow on the existing worker. A superseded result cannot select an earlier song. New Song and Import can open on a checked library without building a new songbook file. An unchanged draft also avoids a rewrite when the Android picker pauses the app.

## Measurements

Three trials per build and library size. The 560-song file contained 899,262 bytes. Each synthetic chart had forty verses, CRLF line endings, Unicode and 200 chord spans. These are median host Lua measurements in bytes.

| Measurement | Previous APK | Updated APK |
| --- | ---: | ---: |
| Lua heap retained after opening a song and collecting garbage | 4,101,635 | 2,342,859 |
| Highest sampled Lua heap when saving New Song | 9,049,924 | 4,415,856 |
| Highest sampled Lua heap when saving one imported song | 9,064,794 | 4,412,932 |
| Highest sampled Lua heap when saving two files and a setlist | 8,765,865 | 4,346,456 |
| Increase over starting heap when showing New Song | 903,829 | 1,280 |
| Increase over starting heap when showing Import | 906,556 | 2,334 |
| Bytes staged by showing New Song | 899,263 | 0 |
| Bytes staged by showing Import | 900,877 | 0 |
| Checked save request for one imported song | 7,200 | 1,709 |
| Final batch structure request | 10,757 | 163 |

The number of synchronous checked calls before the first Open model fell from one to zero. Before and after files contain all trials. Each run compares the persisted bytes with an independent encoder. The timing column counts parent CPU to the first presentation callback, excluding transport. It cannot estimate tap-to-display time.

The benchmark loads Lua modules extracted from the two signed packages, using Linux x86_64 and Lua 5.4. Both revisions send requests to the same host build of the checked Idriç reader under Chez. The picker, storage, display and worker delivery are simulated. The high sample is the largest value observed at callback and tick boundaries under normal GC. It can miss temporary allocations. It excludes Android Views, the managed runtime, native buffers, the host subprocess and graphics. The edited DEX has separate structural checks. Physical C67 install, latency and process memory are unknown.

## Scope and limits

- Repeated complete lines share one recognition result per batch. Full-chart comparisons check mixed line endings, emoji, brackets, key changes, capo, transposition and all three coordinate systems. Android consumes UTF-16 ranges directly.
- An admitted song index supplies the first unused decimal ID. Each addition or edit checks its own chart. An edit keeps the original backup. Batch validation includes all changes, selected song and referenced old songs. Exact saved bytes, repeated entries and rollback are tested.
- Ordinary chart requests target 8 KiB on save and 4 KiB for recognition. To keep the original semantics, recognition keeps a whole line together and cleanup protects a possible header and the following 64 lines. Long lines and overlapping cleanup windows can exceed the targets. Very large files and unusual dictionaries can still consume substantial memory.
- Existing songbooks are still read and verified on startup. Smaller validation groups trade more worker requests for smaller managed allocations. The 560-song fixture required 57 startup checks, previously 29. The initial raw file, decoded songs, final cross-reference check, Android text controls and whole-file atomic writes remain. File checks before accepting delayed replies guard against overwriting external edits. A failed import leaves the draft available for retry.
- No songbook format migration. No merge, release or install was performed.

## Source and package identity

The C67 development package is org.isomorphisms.chordreader.dev, launcher Chord Changes, ARM64, version 0.2-dev (1002), 1,274,734 bytes. This is an asset update of the previous C67 startup build. It retains its version, manifest, listener, native library, resources and public development signer. See packages.sha256, signature.txt, alignment.txt, changed-payloads.txt and payloads.sha256. Android Build Tools 35.0.0 verified v1, v2 and v3. The actual installed version and signer are unknown. Preserve the existing app and its private library if Android refuses replacement.

The four edited Lua modules were read back from the signed package. The fifth changed payload is the previously built 609,368-byte degree-first managed DEX from the December 14 application change. Its SHA-256 is dfe0436d28f7a686d366320b3c8201a01f7f8b998718b9846e94e7a8864755a2. The original DEX is byte-identical to that change's recorded input. The new DEX exports Idric.Generated.application_request. See application-dex.txt for the original comparison.

- Apply from-eb50c84.patch alone to [the public base](https://github.com/dilapidated-shed/tablature/tree/eb50c84bb5fb0448dd47dacb0fe075add62527ce). It includes the intervening C67 import, UI and startup work. Its application was verified against the affected base files and all five packaged Lua modules.
- Alternatively, from-a6f7037.patch contains only this iteration, starting at the saved December 14 application snapshot a6f7037da4f14a8d8d9d5d9b8b81c40801ef6bd7.
- reader-sources.bundle holds the local source subset and tests at 3f6ff546f3c3e5d52d61f02d38a5f5c338d5bd40 on perf/song-memory. It omits unrelated project files and external build dependencies. Use the cumulative patch with the full repository for a fresh build.
- The checked host core passed 6,953 tests and both negative type controls. Files under tests/ include the real host integrations, simulated transport controls, reference comparisons and the degree-plan result. The benchmark in contingency/song-memory-benchmark.lua takes a source root with the extracted modules under contingency, a compiled CheckedRequest executable, a trial label and the number of rounds. The APK asset music.lua corresponds to contingency/managed-music.lua.

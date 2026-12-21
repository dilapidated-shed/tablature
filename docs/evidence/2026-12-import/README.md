# Import and reader memory

The 9,064,794-byte sample in the December 18 before.tsv was the entire sampled host Lua heap during save-one. It started at 4,108,774 bytes. The pick-one simulation rose by 15,704 bytes. Neither measured a phone process. The previous song-load build already reduced save-one to 4,412,932 bytes in that experiment. Historical callback highs and the allocator peaks below have different definitions and fixtures.

## Fresh comparison

Base is the December 18 source bundle at 3f6ff54, matching the saved Song-Load APK. The native rebuild of the base matched the packaged ARM64 library byte for byte. The integrated version includes multi-file review, checked background opening, screen-on, search feedback and recognition reuse. The linked GitHub branch alone predates these local improvements. The new build changes only app.lua and libchordreader.so among 53 package payloads. It preserves the development package, version, signer, library framing, original text backups, managed DEX and atomic staging.

Host medians over three trials with 560 songs initially and a 1,024-byte import. A new-song save precedes import, so the comparison reads 900,876 bytes at resume and Save. The imported library contains 562 songs and 901,920 bytes. Peak denotes extra Lua bytes over each action’s collected starting heap. Retained is after collection minus before. Negative values include data released by the previous screen.

| Action | Old peak B | New peak B | New retained B | Old / new host CPU µs |
|---|---:|---:|---:|---:|
| Show import | 2,376 | 2,376 | −1,190 | 13 / 19 |
| Launch picker | 2,360 | 298 | 192 | 9 / 4 |
| Pause | 973 | 1,037 | 320 | 13 / 16 |
| Selected | 2,478 | 2,478 | 402 | 11 / 12 |
| Resume | 901,814 | 943 | 256 | 590 / 310 |
| Receive text | 4,629 | 4,629 | 1,159 | 32 / 36 |
| Save and show chart | 2,031,615 | 1,151,856 | 70,833 | 6,278 / 5,801 |
| Reopen imported chart | 1,940,761 | 930,202 | −1,123 | 1,650 / 1,171 |
| First open of existing chart | 1,943,220 | 1,045,062 | 51,317 | 1,817 / 2,029 |

Parent CPU includes comparing disk bytes and rendering the Lua model. It excludes checked worker execution, request transport and writing staged data. Timing is noisy under concurrent host loads. First open of an existing chart got slower in this case. There is no general latency claim. Reopen reuses chart recognition. The separate open row measures the first uncached chart. The imported chart repeats a chord-dense line. Identical lines compress well during recognition, while hundreds of displayed chord spans cost memory.

At 2, 56 and 560 initial songs, receiving 1 KiB always added 4,629 peak bytes. Reopening it added 18,466, 104,259 and 930,202. Holding the library at 560 and varying chart bytes from 256 to 1,024 to 4,096 gave 3,093, 4,629 and 10,795 peak bytes on receipt. Save still produces a complete new file. The disk worker still copies it once into native memory. Startup still loads and validates all records. The remaining costs are visible in medians.tsv.

## Allocation boundaries

* The system picker runs outside the tested Lua state. The successful launch path now leaves the editor intact, removing one presentation callback. This avoids rebuilding the form on that path. Selection progress and text review still present normally.
* The Android stream helper reserves 8,192 native bytes and an 8,192-byte Java byte array for the tested sizes. JNI copies the actual bytes to C. Lua receives a string. The Views use UTF-16. These are source-level capacities and copy paths. Android allocator overhead, Java objects, process PSS and screen drawing are unmeasured.
* For an unchanged file, the C comparator reads an 8 KiB block at a time against the live immutable snapshot. It checks EOF and errors. A mismatch on resume takes the normal full reload path. A mismatch during delayed work rejects the operation. This preserves the existing check timing, including its limits against a concurrent writer between check and rename.
* Lua's table.concat builds an intermediate buffer. The bounded stack join uses lua_concat to copy strings directly into the final Lua string. Beyond 8,192 parts or on insufficient stack the existing table.concat path remains. Neither implementation interprets music or validates reader transitions.
* At 560 songs the 1 KiB save sends three checked inputs of 1,142, 17 and 97 bytes in both builds. Cached reopen sends 100 bytes. These are wire sizes. They do not measure Idriç allocations in ART. No compiler change was justified.

## Reproduction

Run from the new source root on Linux. Build Lua 5.4.8 with -rdynamic and build the meter with cc -shared -Wl,-z,nodelete -fPIC -O2 -I../lua perf/meter.c -o meter-final.so. The allocator callback must stay loaded through Lua shutdown. Run the host with perf/controls.lua. For each variant run the same host with perf/import.lua ROOT CHECKED_REQUEST LABEL 3 SONGS BYTES. ROOT selects the old or new contingency directory's parent. SONGS is 2, 56 or 560 and BYTES is 256, 1024 or 4096. CHECKED_REQUEST is the live Chez program from CheckedRequest.idric. See the raw trials and summarize.py. A first-model time of −1 means no presentation callback. The harness checks exact independent persisted bytes, chart text, spans and worker completion. It simulates Android events, stage acknowledgements, UI and picker. It uses temporary files and the production join and comparison helpers. The host compiler 2bce7677f needed U+2212 spelled as ASCII subtraction in a temporary host copy. The APK retains the previously compiled DEX unchanged.

## Android follow-up

No Android emulator, adb runtime or connected physical C67 was available. The optional host script device.py records separate dumpsys meminfo samples for the app and the actual picker package. Its Android path is untested. Identify the foreground picker package on that target. Invoke python3 perf/device.py ADB SERIAL PICKER_PACKAGE OUTPUT_DIRECTORY SAMPLE_COUNT. Use a new directory per target and trial. Hold the library, import form, picker, returned draft and saved reader for several samples each. Repeat with cancellation and compare cold versus warm picker runs. Treat missing processes as missing samples. Compare total PSS and private dirty by PID, including native, Dalvik, graphics and Views. Lua is part of native memory. Avoid adding them together. Capture timing separately without dumpsys polling. The logs record event Lua KiB, stream capacity, checked request sizes and elapsed time, View reuse and stage writes. Events and samples can miss transient allocations. Attribution within ART requires a separate allocation trace. Keep physical and emulator records separate.

## Source and build records

reader.bundle contains the saved source subset and the new local perf/import-cost branch. Clone with git clone -b perf/import-cost reader.bundle reader. For a full project, apply from-eb50c84.patch to dilapidated-shed/tablature at eb50c84bb5fb0448dd47dacb0fe075add62527ce and then import.patch. The unchanged platform headers are included separately for the subset. December18.md describes the earlier work only. The new build uses NDK r29, ARM64 API 21, Lua v5.4.8 from lua/lua, Android Build Tools 35.0.0 and the public Wegert development signer. The base native rebuild matched the original SHA-256 in digests.txt. The new APK was assembled by replacing the two payloads in the prior signed package, realigning and signing, then checking all payload entries. The GitHub branches were not changed.

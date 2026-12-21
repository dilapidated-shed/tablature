# Proposed first-result experiment (review only)

Base: [b56719fc42028b7b57247fe157e41d4d7c48c4fd](https://github.com/dilapidated-shed/tablature/tree/b56719fc42028b7b57247fe157e41d4d7c48c4fd), [issue #15](https://github.com/dilapidated-shed/tablature/issues/15). Do not modify the production UI or persisted state before the separate experiment is accepted.

## Baseline and proposed override

The inspected `android-native/platform.c:ANativeActivity_onCreate` creates the reader via `reader_start`; `android-native/lua-runtime.c:reader_start` creates Lua, registers libraries, loads checked DEX and requires `app`; `contingency/app.lua` restores state and uses `platform.present`. `platform_present` constructs Views and calls `setContentView`. This is not a display receipt. `ManagedCore.idric:request ('j' :: source)` decodes checked state, calls `reader_view`, returns text and span rows together. Preserve that boundary and exact refusal semantics. Current dictionary lookup is already lazy in `app.lua:dictionary()`; do not claim a new savings without measurement.

Default proposed first content: static offline instruction, e.g. "Chord Changes — import a plain-text chord chart and transpose it without changing the source", alongside an honest restoration notice. Android Back remains available. It is neither a verified cached preview nor a fully functional chart. It should be rendered using the existing View/platform-text route first to isolate scheduling; native bitmap digits are only a separate representation experiment. Override: choose the actual checked chart with enabled controls as first result, promoting the full restore/render path. A real persisted preview would require exact checked revision, transposition, capo, display key, viewport and validity; never present unvalidated bytes as current chart. No new cache in this increment.

Proposed implementation targets (not implemented in this review):

1. `platform.c`: add a named `present_first_shell` using existing Views, `start_checked_reader` entry, one-shot display-boundary adapter and generation-scoped completion. Don't call `reader_start` synchronously before the shell when selecting this profile. Measure actual display separately from `setContentView`; a posted callback is not proof of display. The initial Activity must return to the event loop. If display evidence is unavailable, explicitly label an approximation (e.g. frame committed), not "displayed". No extra process.
2. `lua-runtime.c`: break existing `reader_start` into named boot, DEX load, app create, checked restore, and checked render/presentation responsibilities only where ownership allows. Keep Lua and JNI/thread confinement; do not move the current `reader_start` wholesale to a worker because it may construct Android Views. First safe experiment may start deferred work on the UI thread after boundary, but measure blocking after the shell. If long pauses remain, split pure checked computation/storage onto a single bounded worker with its own allowed state, hand back immutable result, and do all View updates on the UI thread. Do not add a scheduler. If work cannot be split without changing semantics, retain original profile.
3. `contingency/app.lua`: chart actions disabled until checked restore and `j` reply succeed. Explicit failure/retry, no fabricated chart, no unchecked fallback parser, preserve saved bytes and atomic writes. Ignore callbacks for an obsolete Activity generation; cancel/cleanup on destroy. A user tapping before readiness cannot trigger duplicate initialization; on-demand capability initializes once with explicit loading/failure. `dictionary()` remains on demand.
4. `ci` / `AndroidAcceptance.idric`: add tests for first-shell content, early unavailable actions, successful checked chart restore, malformed saved-state refusal, recreation during deferred work, unchanged source chart, and first subsequent tap. Preserve current `Makefile.idric` tests, `j`/`b+c` independent comparisons, existing signed package and provenance gates. Only change one variable per causal experiment.

## Measurement

Use `docs/startup-latency.md` existing tags (`DEX_LOAD`, `APPLICATION_STARTUP`, `IDRIC_REQUEST j`, `VIEW_PRESENT`, `EVENT_LATENCY`) and append elapsed monotonic markers `FIRST_SHELL_CONSTRUCTED`, `FIRST_SHELL_COMMITTED` (if available), `READER_START`, `CHECKED_RESTORE_COMPLETE`, `CHART_ACTIONS_READY`, `FIRST_CHECKED_ACTION_COMPLETE` with generation and launch identity. `FIRST_SHELL_COMMITTED` is not physical screen visibility. `am start -W` is Activity Manager timing, not the final chart/input timing. Report system splash separately.

Use the same renderer and startup fixtures (empty, selected 45-line and 450-line chart, populated library, corrupted fixture) in each build. Compare baseline and one-phase-change candidate with matching signers, optimization level, ABI, APK digests, OS, DEX-cache status, storage state, device temperature, refresh rate and launch method. Run both profiles in alternating order, at least 20 launches per profile/fixture/cache condition; report individual trials, median and p90 (state sample size), first checked-action and post-shell stall. A force-stopped process is not a cold storage cache. Never clear the user's app data. A separate disposable test package/device is necessary for controlled cold-cache/corrupt-state inputs.

On an authorized test device, use existing known development component `org.isomorphisms.chordreader.dev/org.isomorphisms.NativeViewActivity`:

```
export ANDROID_SERIAL=YOUR_TEST_SERIAL
adb -s "$ANDROID_SERIAL" shell getprop ro.build.fingerprint
adb -s "$ANDROID_SERIAL" shell getprop ro.product.cpu.abi
adb -s "$ANDROID_SERIAL" shell dumpsys package org.isomorphisms.chordreader.dev > package.txt
adb -s "$ANDROID_SERIAL" shell am force-stop org.isomorphisms.chordreader.dev
adb -s "$ANDROID_SERIAL" shell am start -W -n org.isomorphisms.chordreader.dev/org.isomorphisms.NativeViewActivity > launch.txt
# On actual screen, exercise the same checked semitone action once it is enabled.
adb -s "$ANDROID_SERIAL" logcat -d -v threadtime -s ChordReader:I ActivityTaskManager:I > launch-and-action.log
adb -s "$ANDROID_SERIAL" shell dumpsys meminfo org.isomorphisms.chordreader.dev > meminfo.txt
```

Capture a Perfetto trace with SurfaceFlinger frame timeline on API34 when available, correlate application frame identity and timestamps (do not equate platform view construction, app frame commit and actual presentation). For physical display and first successful input, cross-check with an external high-speed recording or an instrumented display/input observation; label unavailable evidence `NOT_RUN`. Record `meminfo` as snapshot PSS/RSS/heap summaries, not cumulative allocations. Instrument font-owned allocation/copy paths and measure retained memory separately from total process heap and renderer upload. An early shell that merely moves a 1.4-second pause to the first tap is a regression, not a startup success.

No platform changes, installed APK, new performance number or physical-device result are represented by this proposal.

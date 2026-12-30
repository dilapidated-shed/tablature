# Restored reader frame and first input

The observer extends the hosted Android acceptance test. Its input is a
fresh process after force-stop, with the existing scrolled chart and the
verified DEX cache intact. Its output is a per-run log and a TSV receipt.
The Activity layer, the first app presentation and the first verified
input are three distinct observations.

## Types and constraints

* `fresh_layer : Text → Text → Maybe Text` compares two SurfaceFlinger
  inventories. Require a unique newly created application buffer layer.
* `first_present : Integer → Integer → Text → Maybe Integer` takes the
  first View time, tap marker and layer history. Times are device
  monotonic nanoseconds. A missing value means no usable frame evidence.
* `interaction_times` reads two device log markers and the exact main
  thread's first View and completed input. Validate the transition with a
  fresh accessibility tree, and verify that the same PID stayed live.

This test injects a real tap only after the existing restoration assertions.
The observed time from the launch command through the first successful
callback includes waits for the checked chart, the library, scrolling,
ADB and accessibility. It is an upper bound on when that input could work.
The tap command to callback interval includes Android's input command startup.
Neither measures when the resulting pixels appear or when Songs first works.

## What the emulator records

The workflow retains `build/exec/android-startup-<run>-api<level>*`. Pair
the trial with the same run and API's `android-emulator.receipt.tsv` for
the emulator fingerprint and installed APK digest. The TSV reports elapsed
nanoseconds from a marker written immediately before `am start` in the
device shell. A second marker immediately precedes `input tap`. Android
[logcat's monotonic conversion](https://android.googlesource.com/platform/system/logging/+/refs/heads/master/liblog/logprint.cpp)
supplies the app and shell times at microsecond resolution. The raw
process log also retains ART warnings. The trial includes cold process
creation and allows warm filesystem pages.

For one exact Activity layer created after force-stop, the frame source
is [SurfaceFlinger's frame history](https://android.googlesource.com/platform/frameworks/native/+/ee4bf4c9660809e7fb967cccfd6bdcfc67b3b113/services/surfaceflinger/FrameTracker.cpp#238).
The observer reads the first nonempty slot in the [128-slot ring](https://android.googlesource.com/platform/frameworks/native/+/refs/heads/android10-s3-release/services/surfaceflinger/FrameTracker.h).
The dump omits the current slot. The first actual presentation timestamp
must lie between the app's initial View construction log and the tap command.
A missing or ambiguous surface, truncated or full ring, unresolved first
fence or inconsistent clock yields `UNKNOWN`. There is no substitute from
the splash, a later frame or `VIEW_PRESENT`. The raw inventories and history
stay in the surface log. SurfaceFlinger can [use a refresh timestamp when a fence is absent](https://android.googlesource.com/platform/frameworks/native/+/544b11d/services/surfaceflinger/Layer.cpp#1074).
This measures the compositor's report for the app buffer. Which chart text
was visible and when a physical display emitted light remain unverified.

The input probe reuses the first ready reader's accessibility bounds.
It requires a successful main-thread Key & capo callback and then observes
both capo controls. It closes the panel before the existing background test.
Missing event evidence fails the input test independently of the frame result.

## Preview before managed load

This experiment keeps the existing platform Views and the exact checked
requests. One saved Activity has a read-only preview, then one outstanding
request. The first request owns an independent class loader reference,
asset manager reference and private paths. Only polling that same completed
request can transfer the resolved methods to the Activity. Failure leaves
the songbook locked. Destruction drops the result without waiting on ART.
A new installation keeps eager loading for the immediately editable UI.

The effectful Android boundary supplies thread IDs, bytes and clocks.
The Idriç observation `worker_load : Text → Text → Bool` takes the fresh
PID and its log. It requires exactly one successful off-main DEX load
between the source preview and recognition. Refuse duplicates, wrong
threads, reordered loads and failed loads independently of UI success.
`observe_restoration` keeps its device-clock and fresh-layer checks.
Each repeated launch needs its own nonce, new PID, unchanged library,
fresh layer inventory, checked chart, saved viewport and verified input.
A missing first presentation remains unknown. Class loading, recognition,
layout and rendering can overlap. Never sum their intervals.

The first two diagnostic markers are `ACTIVITY_CREATE` at native entry
and `LIBRARY_READ` after a successful read and Lua copy. On a saved
launch the startup summary now reports `after_lua_ms` from Lua setup
through app creation. A DEX load can finish on either side of this
summary. The per-trial `-gfxinfo.log` captures Android frame statistics
after the timed input, including the earlier drawing and swap work when
available. No drawing timestamp is used as the presentation clock.

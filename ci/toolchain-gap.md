# Declared native toolchain boundary

This application selects Android NDK 29.0.14206865 for its ordinary C Android
ABI, foreign Lua 5.4.8 runtime and unmodified shared AI-CI host verifier.
ARM32 links the API19 sysroot from NDK 25.2.9519653 because NDK29 no longer
ships API19 link stubs. ARM64 targets API21 and 16 KiB load alignment.

The JNI, foreign Lua and shared verifier stages retain their NDK qualifications
and the ICK revision evaluated for those stages in `ci/build-toolchain.tsv`.
The independent DEX reader uses the signing action’s host ICK revision
c61e448251744a2f40ad743ebef1a027bdcd2f9d. Both steps use the same compiler
checkout, build directory and qualified executable.

For a local build, use the reader revision pinned in
[`idric-chordreader.yml`](../.github/workflows/idric-chordreader.yml). Run
`make check` in that checkout with `ICK` set to the qualified compiler path.
Export `ANDROID_DEX_READER` as the absolute path to its `build/read-dex` and
`ANDROID_DEX_READER_SHA256` as the SHA-256 of that tested executable.
Set `ANDROID_GREASE` and `ANDROID_NDK_REPO` as in the workflow.
`make -f Makefile.idric verify-managed-exports` checks all four public
static music exports. The `verify-listener` target checks the shared View
callback contract, including the listener interface and native methods.
Each signed APK must contain both DEX inputs byte-for-byte.

Before each emulator run, `verify-art-inputs` checks the same four signatures
in the candidate and the deliberately broken implementation. It checks the
assembled runner's main method, call sites and failure exit call. Smali still
assembles this independent runner. Only execution on ART can establish the
40 assertions and rejection of the broken implementation.

The checked Idriç compiler is a separate language stage. Its retained bootstrap,
typechecking and backend receipts are not counted as NDK musical execution.
The accepted historical pitch-only candidate labelled its remaining decisions
C+Lua. The completion candidate compiles Music, Chart, Key and Reader through
the canonical managed DEX backend. EVIDENCE.md records actual managed ART
checkpoints; per-run receipts qualify each exact-source application candidate.

Grease was absent from the original fallback host. The completion workflow now
builds and smoke-tests dilapidated-shed/grease at
f19c94c6df18cddbdc1e81463e5bd689533e3c13, including its pinned source submodule,
through the maintained isomorphisms/catfood bootstrap at
609a9628d5a52860f956bf62e0914a0cd03292ae. ANDROID_GREASE names that executable
for the canonical Grease packager. Existing fixed Make and bootstrap interfaces
remain separate from the application runtime; no alternative shell packager
is introduced.
